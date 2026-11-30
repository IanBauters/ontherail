extends SceneTree
## Standalone timing probe. Builds the route meshes one stage at a time and
## reports where the time goes, so a hang can be attributed to a stage rather
## than guessed at.
##
## Output goes to a log file and is flushed after every line, because Godot
## buffers stdout when it is redirected and a hang would otherwise show nothing.
##
##   godot --headless --path . --script tools/probe_mesh.gd

var _log: FileAccess


func _log_line(text: String) -> void:
	_log.store_line(text)
	_log.flush()
	print(text)


func _init() -> void:
	_log = FileAccess.open("user://probe_mesh.log", FileAccess.WRITE)
	_log_line("probe: start")

	var t0 := Time.get_ticks_msec()
	var t := TrackData.new()
	var ok := t.load_route("res://routes/kortrijk-gent-brussels")
	_log_line("probe: load route        %d ms (ok=%s, n=%d)" % [
			Time.get_ticks_msec() - t0, str(ok), t.sample_count])

	var chunks := int(ceil(t.length / TrackMesh.CHUNK_M))
	_log_line("probe: chunks to build   %d" % chunks)

	for c in mini(chunks, 3):
		var s0 := c * TrackMesh.CHUNK_M
		var s1 := minf(t.length, s0 + TrackMesh.CHUNK_M)
		var tc := Time.get_ticks_msec()
		TrackMesh._ribbon(t, s0, s1, TrackMesh.BALLAST_HALF_WIDTH,
				-TrackMesh.BALLAST_DROP)
		var t1 := Time.get_ticks_msec()
		TrackMesh._rail_prism(t, s0, s1, 0.7175)
		_log_line("probe: chunk %2d  ballast %4d ms  rail %4d ms" % [
				c, t1 - tc, Time.get_ticks_msec() - t1])

	t0 = Time.get_ticks_msec()
	TrackMesh.build_sleepers(t, 5000.0)
	_log_line("probe: sleepers          %d ms" % (Time.get_ticks_msec() - t0))

	t0 = Time.get_ticks_msec()
	var root := Node3D.new()
	TrackMesh.build_ground(t, root)
	_log_line("probe: ground            %d ms" % (Time.get_ticks_msec() - t0))

	_log_line("probe: done")
	_log.close()
	quit()
