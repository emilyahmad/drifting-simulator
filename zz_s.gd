extends SceneTree
func _initialize() -> void:
	var t := Time.get_ticks_msec()
	var d: Dictionary = load("res://scripts/street_life.gd")._build_sounds()
	print("sfx ms ", Time.get_ticks_msec() - t)
	for k in d:
		var w: AudioStreamWAV = d[k]
		var peak := 0
		var rms := 0.0
		for i in range(0, w.data.size(), 2):
			var v := absi(w.data.decode_s16(i))
			peak = maxi(peak, v)
			rms += v * v
		print(k, " len ", w.data.size() / 2 / 22050.0, " peak ", peak, " rms ", sqrt(rms / (w.data.size() / 2)))
		w.save_to_wav("res://zz_out/" + k + ".wav")
	quit()
