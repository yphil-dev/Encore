extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame

	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("Usage: playsfx <sound_name>")
		quit()
		return

	var sound_name: String = args[0]
	var sfx := root.get_node_or_null("SFX")
	if sfx == null:
		push_error("SFX autoload not found on /root/SFX")
		quit()
		return

	if not sfx._sounds.has(sound_name):
		print("Unknown sound '%s'. Available: %s" % [sound_name, ", ".join(sfx._sounds.keys())])
		quit()
		return

	var stream: AudioStreamWAV = sfx._sounds[sound_name]
	if stream.resource_path != "" and FileAccess.file_exists(stream.resource_path):
		OS.execute("aplay", ["-q", ProjectSettings.globalize_path(stream.resource_path)])
		quit()
		return

	var tmp_dir := OS.get_environment("HOME") + "/tmp"
	var tmp_wav := tmp_dir + "/_preview_sfx.wav"
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	stream.save_to_wav(tmp_wav)
	OS.execute("aplay", ["-q", tmp_wav])
	quit()
