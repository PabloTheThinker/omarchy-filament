.pragma library

// Kept in step with `voxtype config get audio.max_duration_secs`.
// The card's timer and safety rail use this only for display; the daemon's
// value is the one that actually stops a recording.
var MAX_RECORD_SECS = 600
