package com.guotaohu.soundisle.ui

/** Distances in dp and velocities in dp/s. A short intentional flick also dismisses. */
internal fun shouldCollapse(distance: Float, velocity: Float): Boolean =
    velocity > -700f && (distance >= 120f || (distance >= 24f && velocity >= 850f))
