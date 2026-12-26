package com.guotaohu.soundisle.library

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.net.WikiProfile
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Everything the screens show, worked out once whenever the songs change. */
class LibrarySnapshot(
    found: List<Track>,
    years: Map<String, Int>,
    covers: Map<String, String> = emptyMap(),
    photos: Map<String, String> = emptyMap(),
) {
    /** Songs whose album has no cover of its own get the one found online. */
    val tracks: List<Track> = if (covers.isEmpty()) found else found.map { t ->
        if (t.artwork != null) t else covers[t.albumId]?.takeIf { it.isNotEmpty() }?.let { t.copy(artwork = it) } ?: t
    }
    val byId: Map<String, Track> = tracks.associateBy { it.id }
    val albums: List<Album> = tracks.groupBy { it.albumId }
        .map { (id, songs) -> Album(id, songs.inAlbumOrder(), years[id]?.takeIf { it > 0 }) }
        .sortedBy { it.sortKey }
    val albumById: Map<String, Album> = albums.associateBy { it.id }
    val artists: List<Artist> = tracks.groupBy { it.artistId }
        .map { (id, songs) -> Artist(id, songs, photos[id]?.takeIf { it.isNotEmpty() }) }
        .sortedBy { it.sortKey }
    val artistById: Map<String, Artist> = artists.associateBy { it.id }
    val songs: List<Track> = tracks.sortedBy { it.titleSort }

    companion object {
        val empty = LibrarySnapshot(emptyList(), emptyMap())
    }
}

/** Progress of a folder scan: how many audio files have been looked at. */
data class ScanState(val files: Int)

/**
 * The music library: picked folders, the songs found in them, favourites and album years found online.
 * Kept as JSON in the app's own storage; the music files themselves are never moved or changed.
 */
object Library {
    private const val VERSION = 2
    private lateinit var app: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val diskLock = Mutex()
    private var cache: Map<String, CachedMeta> = emptyMap()
    private var scanJob: Job? = null
    private var yearJob: Job? = null
    private var coverJob: Job? = null
    private var photoJob: Job? = null

    private val _folders = MutableStateFlow<List<String>>(emptyList())
    val folders: StateFlow<List<String>> = _folders.asStateFlow()
    private val _tracks = MutableStateFlow<List<Track>>(emptyList())
    private val _favorites = MutableStateFlow<Set<String>>(emptySet())
    val favorites: StateFlow<Set<String>> = _favorites.asStateFlow()
    private val _years = MutableStateFlow<Map<String, Int>>(emptyMap())
    /** Album id → cover file found online, or "" when none was found. */
    private val _covers = MutableStateFlow<Map<String, String>>(emptyMap())
    /** Artist id → photo file found online, or "" when none was found. */
    private val _photos = MutableStateFlow<Map<String, String>>(emptyMap())
    private val _scan = MutableStateFlow<ScanState?>(null)
    val scan: StateFlow<ScanState?> = _scan.asStateFlow()
    private val _loaded = MutableStateFlow(false)
    val loaded: StateFlow<Boolean> = _loaded.asStateFlow()

    /** Songs taken out of the library; their files stay. */
    private val _hidden = MutableStateFlow<Set<String>>(emptySet())
    val hidden: StateFlow<Set<String>> = _hidden.asStateFlow()
    /** Encyclopedia texts picked for albums ("album:…") and singers ("artist:…"). */
    private val _profiles = MutableStateFlow<Map<String, WikiProfile>>(emptyMap())
    val profiles: StateFlow<Map<String, WikiProfile>> = _profiles.asStateFlow()

    val snapshot: StateFlow<LibrarySnapshot> = combine(_tracks, _years, _covers, _photos, _hidden) { t, y, c, p, h ->
        LibrarySnapshot(if (h.isEmpty()) t else t.filter { it.id !in h }, y, c, p)
    }
        .stateIn(scope, SharingStarted.Eagerly, LibrarySnapshot.empty)

    private val libraryFile get() = File(app.filesDir, "library.json")
    private val extrasFile get() = File(app.filesDir, "extras.json")

    fun init(context: Context) {
        app = context.applicationContext
        scope.launch {
            withContext(Dispatchers.IO) { load() }
            _loaded.value = true
            if (_folders.value.isNotEmpty()) rescan()
        }
        snapshot.onEach {
            if (Prefs.albumYearsOnline.value) findYears()
            if (Prefs.albumCoversOnline.value) findCovers()
            if (Prefs.artistPhotosOnline.value) findPhotos()
        }.launchIn(scope)
    }

    // MARK: Folders

    fun addFolder(uri: Uri) {
        runCatching {
            app.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val value = uri.toString()
        if (value !in _folders.value) _folders.value = _folders.value + value
        rescan()
    }

    fun removeFolder(uri: String) {
        _folders.value = _folders.value - uri
        runCatching {
            app.contentResolver.releasePersistableUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        rescan()
    }

    fun rescan() {
        scanJob?.cancel()
        scanJob = scope.launch {
            _scan.value = ScanState(0)
            try {
                val granted = app.contentResolver.persistedUriPermissions.map { it.uri.toString() }.toSet()
                val trees = _folders.value.filter { it in granted }.map { Uri.parse(it) }
                val scanner = Scanner(app) { count -> _scan.value = ScanState(count) }
                val (tracks, newCache) = scanner.scan(trees, cache)
                cache = newCache
                _tracks.value = tracks
                save()
            } finally {
                _scan.value = null
            }
        }
    }

    // MARK: Favourites

    fun toggleFavorite(id: String) {
        _favorites.value = if (id in _favorites.value) _favorites.value - id else _favorites.value + id
        scope.launch { saveExtras() }
    }

    // MARK: Taken out by hand, and encyclopedia texts

    fun hide(id: String) {
        _hidden.value = _hidden.value + id
        scope.launch { saveExtras() }
    }

    fun showHidden() {
        _hidden.value = emptySet()
        scope.launch { saveExtras() }
    }

    fun setProfile(key: String, profile: WikiProfile?) {
        _profiles.value = if (profile == null) _profiles.value - key else _profiles.value + (key to profile)
        scope.launch { saveExtras() }
    }

    /** A song opened from another app (「用声屿打开」); not added to the library. */
    suspend fun openFile(uri: Uri): Track = withContext(Dispatchers.IO) {
        val name = runCatching {
            app.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull() ?: uri.lastPathSegment?.substringAfterLast('/') ?: "音乐"
        Scanner(app) {}.single(uri, name)
    }

    // MARK: Album years

    /** Albums whose files carry no year: ask iTunes and MusicBrainz, one album at a time. */
    fun findYears(retryMissing: Boolean = false) {
        if (retryMissing) _years.value = _years.value.filterValues { it > 0 }
        if (yearJob?.isActive == true) return
        yearJob = scope.launch {
            delay(1500)
            var changed = false
            while (Prefs.albumYearsOnline.value) {
                val album = snapshot.value.albums.firstOrNull { it.year == null && it.id !in _years.value } ?: break
                val year = try {
                    MusicServices.albumYear(album.name, album.artist) ?: 0
                } catch (_: MusicServices.Unreachable) {
                    break   // offline: try again next time
                }
                _years.value = _years.value + (album.id to year)
                changed = true
            }
            if (changed) saveExtras()
        }
    }

    // MARK: Covers and photos

    private val coverDir get() = File(app.filesDir, "covers")
    private val photoDir get() = File(app.filesDir, "photos")

    /** Albums without any cover: look online, one album at a time. */
    fun findCovers(retryMissing: Boolean = false) {
        if (retryMissing) _covers.value = _covers.value.filterValues { it.isNotEmpty() }
        if (coverJob?.isActive == true) return
        coverJob = scope.launch {
            delay(2500)
            var changed = false
            val deferred = mutableSetOf<String>()
            while (Prefs.albumCoversOnline.value) {
                val album = snapshot.value.albums.firstOrNull {
                    it.id !in deferred && it.artwork == null && it.id !in _covers.value && it.name != com.guotaohu.soundisle.core.UNKNOWN_ALBUM
                } ?: break
                val path = try {
                    val file = File(coverDir, Scanner.id(album.id, null) + ".jpg")
                    val saved = MusicServices.albumCover(album.name, album.artist) { bytes ->
                        withContext(Dispatchers.IO) { Images.save(bytes, file) }
                    }
                    if (saved) file.absolutePath else ""
                } catch (_: MusicServices.Unreachable) {
                    deferred.add(album.id)
                    if (deferred.size >= 3) break
                    delay(300)
                    continue
                }
                _covers.value = _covers.value + (album.id to path)
                changed = true
                delay(300)
            }
            if (changed) saveExtras()
        }
    }

    /** Singers without a photo: look on Wikipedia and NetEase, one at a time. */
    fun findPhotos() {
        if (photoJob?.isActive == true) return
        photoJob = scope.launch {
            delay(4000)
            var changed = false
            val deferred = mutableSetOf<String>()
            while (Prefs.artistPhotosOnline.value) {
                val artist = snapshot.value.artists.firstOrNull {
                    it.id !in deferred && !it.hasPhoto && it.id !in _photos.value && it.name != com.guotaohu.soundisle.core.UNKNOWN_ARTIST
                } ?: break
                val path = try {
                    val file = File(photoDir, Scanner.id(artist.id, null) + ".jpg")
                    val saved = MusicServices.artistPhoto(artist.name) { bytes ->
                        withContext(Dispatchers.IO) { Images.save(bytes, file, limit = 600) }
                    }
                    if (saved) file.absolutePath else ""
                } catch (_: MusicServices.Unreachable) {
                    deferred.add(artist.id)
                    if (deferred.size >= 3) break
                    delay(300)
                    continue
                }
                _photos.value = _photos.value + (artist.id to path)
                changed = true
                delay(300)
            }
            if (changed) saveExtras()
        }
    }

    /** 清除并重新获取: forget every singer photo and look again. */
    fun resetPhotos() {
        photoJob?.cancel()
        scope.launch {
            withContext(Dispatchers.IO) { photoDir.deleteRecursively() }
            _photos.value = emptyMap()
            saveExtras()
            if (Prefs.artistPhotosOnline.value) findPhotos()
        }
    }

    // MARK: Disk

    private fun load() {
        runCatching {
            if (libraryFile.exists()) {
                val o = JSONObject(libraryFile.readText())
                _folders.value = o.optJSONArray("folders")?.let { a -> (0 until a.length()).map { a.getString(it) } } ?: emptyList()
                val tracks = o.optJSONArray("tracks")
                _tracks.value = tracks?.let { a -> (0 until a.length()).map { Track.fromJson(a.getJSONObject(it)) }.distinctBy { it.id } } ?: emptyList()
                // Read again after an update that reads more from the files.
                val meta = o.optJSONObject("meta").takeIf { o.optInt("version") == VERSION }
                if (meta != null) {
                    val map = HashMap<String, CachedMeta>()
                    for (key in meta.keys()) {
                        val m = meta.getJSONObject(key)
                        map[key] = CachedMeta(m.getString("stamp"), Track.fromJson(m.getJSONObject("t")), m.optStringOrNull("sheet"))
                    }
                    cache = map
                }
            }
        }
        runCatching {
            if (extrasFile.exists()) {
                val o = JSONObject(extrasFile.readText())
                _favorites.value = o.optJSONArray("favorites")?.let { a -> (0 until a.length()).map { a.getString(it) }.toSet() } ?: emptySet()
                _hidden.value = o.optJSONArray("hidden")?.let { a -> (0 until a.length()).map { a.getString(it) }.toSet() } ?: emptySet()
                o.optJSONObject("profiles")?.let { p ->
                    _profiles.value = p.keys().asSequence().associateWith { k ->
                        p.getJSONObject(k).let { WikiProfile(it.getString("title"), it.getString("extract"), it.getString("link")) }
                    }
                }
                val years = o.optJSONObject("years")
                if (years != null) _years.value = years.keys().asSequence().associateWith { years.getInt(it) }
                o.optJSONObject("covers")?.let { c -> _covers.value = c.keys().asSequence().associateWith { c.getString(it) }.filterValues { it.isEmpty() || File(it).exists() } }
                o.optJSONObject("photos")?.let { c -> _photos.value = c.keys().asSequence().associateWith { c.getString(it) }.filterValues { it.isEmpty() || File(it).exists() } }
            }
        }
    }

    private suspend fun save() = diskLock.withLock {
        withContext(Dispatchers.IO) {
            val o = JSONObject()
            o.put("version", VERSION)
            o.put("folders", JSONArray(_folders.value))
            o.put("tracks", JSONArray().apply { _tracks.value.forEach { put(it.toJson()) } })
            val meta = JSONObject()
            cache.forEach { (key, value) -> meta.put(key, JSONObject().put("stamp", value.stamp).put("t", value.track.toJson()).apply { value.sheet?.let { put("sheet", it) } }) }
            o.put("meta", meta)
            write(libraryFile, o.toString())
        }
    }

    private suspend fun saveExtras() = diskLock.withLock {
        withContext(Dispatchers.IO) {
            val o = JSONObject()
            o.put("favorites", JSONArray(_favorites.value.toList()))
            o.put("hidden", JSONArray(_hidden.value.toList()))
            o.put("profiles", JSONObject().apply {
                _profiles.value.forEach { (k, p) -> put(k, JSONObject().put("title", p.title).put("extract", p.extract).put("link", p.link)) }
            })
            o.put("years", JSONObject(_years.value as Map<*, *>))
            o.put("covers", JSONObject(_covers.value as Map<*, *>))
            o.put("photos", JSONObject(_photos.value as Map<*, *>))
            write(extrasFile, o.toString())
        }
    }

    private fun write(file: File, text: String) {
        val temp = File(file.parentFile, file.name + ".tmp")
        temp.writeText(text)
        temp.renameTo(file)
    }
}
