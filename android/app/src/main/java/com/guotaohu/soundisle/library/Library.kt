package com.guotaohu.soundisle.library

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.net.MusicServices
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
class LibrarySnapshot(val tracks: List<Track>, years: Map<String, Int>) {
    val byId: Map<String, Track> = tracks.associateBy { it.id }
    val albums: List<Album> = tracks.groupBy { it.albumId }
        .map { (id, songs) -> Album(id, songs.inAlbumOrder(), years[id]?.takeIf { it > 0 }) }
        .sortedBy { it.sortKey }
    val albumById: Map<String, Album> = albums.associateBy { it.id }
    val artists: List<Artist> = tracks.groupBy { it.artistId }.map { (id, songs) -> Artist(id, songs) }.sortedBy { it.sortKey }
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
    private lateinit var app: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val diskLock = Mutex()
    private var cache: Map<String, CachedMeta> = emptyMap()
    private var scanJob: Job? = null
    private var yearJob: Job? = null

    private val _folders = MutableStateFlow<List<String>>(emptyList())
    val folders: StateFlow<List<String>> = _folders.asStateFlow()
    private val _tracks = MutableStateFlow<List<Track>>(emptyList())
    private val _favorites = MutableStateFlow<Set<String>>(emptySet())
    val favorites: StateFlow<Set<String>> = _favorites.asStateFlow()
    private val _years = MutableStateFlow<Map<String, Int>>(emptyMap())
    private val _scan = MutableStateFlow<ScanState?>(null)
    val scan: StateFlow<ScanState?> = _scan.asStateFlow()
    private val _loaded = MutableStateFlow(false)
    val loaded: StateFlow<Boolean> = _loaded.asStateFlow()

    val snapshot: StateFlow<LibrarySnapshot> = combine(_tracks, _years) { t, y -> LibrarySnapshot(t, y) }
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
        snapshot.onEach { if (Prefs.albumYearsOnline.value) findYears() }.launchIn(scope)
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

    // MARK: Disk

    private fun load() {
        runCatching {
            if (libraryFile.exists()) {
                val o = JSONObject(libraryFile.readText())
                _folders.value = o.optJSONArray("folders")?.let { a -> (0 until a.length()).map { a.getString(it) } } ?: emptyList()
                val tracks = o.optJSONArray("tracks")
                _tracks.value = tracks?.let { a -> (0 until a.length()).map { Track.fromJson(a.getJSONObject(it)) } } ?: emptyList()
                val meta = o.optJSONObject("meta")
                if (meta != null) {
                    val map = HashMap<String, CachedMeta>()
                    for (key in meta.keys()) {
                        val m = meta.getJSONObject(key)
                        map[key] = CachedMeta(m.getString("stamp"), Track.fromJson(m.getJSONObject("t")))
                    }
                    cache = map
                }
            }
        }
        runCatching {
            if (extrasFile.exists()) {
                val o = JSONObject(extrasFile.readText())
                _favorites.value = o.optJSONArray("favorites")?.let { a -> (0 until a.length()).map { a.getString(it) }.toSet() } ?: emptySet()
                val years = o.optJSONObject("years")
                if (years != null) _years.value = years.keys().asSequence().associateWith { years.getInt(it) }
            }
        }
    }

    private suspend fun save() = diskLock.withLock {
        withContext(Dispatchers.IO) {
            val o = JSONObject()
            o.put("folders", JSONArray(_folders.value))
            o.put("tracks", JSONArray().apply { _tracks.value.forEach { put(it.toJson()) } })
            val meta = JSONObject()
            cache.forEach { (key, value) -> meta.put(key, JSONObject().put("stamp", value.stamp).put("t", value.track.toJson())) }
            o.put("meta", meta)
            write(libraryFile, o.toString())
        }
    }

    private suspend fun saveExtras() = diskLock.withLock {
        withContext(Dispatchers.IO) {
            val o = JSONObject()
            o.put("favorites", JSONArray(_favorites.value.toList()))
            o.put("years", JSONObject(_years.value as Map<*, *>))
            write(extrasFile, o.toString())
        }
    }

    private fun write(file: File, text: String) {
        val temp = File(file.parentFile, file.name + ".tmp")
        temp.writeText(text)
        temp.renameTo(file)
    }
}
