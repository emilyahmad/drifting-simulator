## Arcade drift car: RigidBody3D with raycast suspension and simple tire forces.
## Rear tires lose grip on handbrake / power-over, with assists to keep slides controllable.
extends RigidBody3D

const PS2 := preload("res://scripts/ps2.gd")
const CarModels := preload("res://scripts/car_models.gd")
const Horn := preload("res://scripts/horn.gd")
const Rocket := preload("res://scripts/rocket.gd")
const Windshield := preload("res://scripts/windshield.gd")
const Terrain := preload("res://scripts/terrain.gd")

# Suspension
const WHEEL_RADIUS := 0.42
const REST_LENGTH := 0.5
const SPRING := 20000.0          # softer = more body roll / pitch
const DAMPER := 1700.0
# Body roll ("floppiness"): a higher centre of mass and tyre forces acting lower down give
# more leverage to tip the car, so hard turns lift the inside wheels onto two.
const COM_HEIGHT := 0.05         # car-local; was -0.35 (very planted)
const TIRE_FORCE_HEIGHT := -0.05 # m above the contact patch while cornering (floppy); was 0.35
const DRIFT_FORCE_HEIGHT := 0.4  # while drifting: planted, so body roll doesn't trip the slide
const ROLL_RESCUE_STRENGTH := 80000.0
const ROLL_RESCUE_DEG := 28.0    # past this lean a righting torque stops a full roll-over
# Drive / brakes
const ENGINE_FORCE := 13000.0
const MAX_SPEED := 52.0          # m/s (~187 km/h)
const REVERSE_SPEED := 12.0
const BRAKE_FORCE := 4500.0
const HANDBRAKE_FORCE := 2200.0
const ROLLING_RESIST := 30.0
const AIR_DRAG := 0.45
# Tires
const LAT_STIFFNESS := 12000.0   # N per m/s of sideways slip
const FRONT_MU := 1.6
const REAR_MU := 1.55
const DRIFT_GRIP := 0.7          # rear grip multiplier while power-sliding
const HANDBRAKE_GRIP := 0.3
const POWER_OVER_GRIP := 0.9     # full steer + full throttle at speed breaks the rear loose
const POWER_OVER_SPEED := 16.0   # m/s (~30 km/h) before power-over kicks in
# Drift assists
const DRIFT_SLIP_ANGLE := 0.28   # rad of body slip that counts as drifting
const COUNTERSTEER_ASSIST := 0.7
const SPIN_LIMIT := 1.1          # rad (~63°); past this a stabilizer pulls the nose back
# Angle hold: in a slide, the steering picks the drift angle and the car settles there.
# Steering into the slide = deep angle, neutral = medium, countersteer = straighten out.
const ANGLE_NEUTRAL := 0.35      # rad (~29°)
const ANGLE_MAX := 0.7           # rad (~52°)
const ANGLE_HOLD_TORQUE := 7000.0
const ANGLE_HOLD_DAMP := 1100.0
const HANDBRAKE_KICK := 3000.0   # yaw torque when you pull the handbrake while steering
const DRIFT_PUSH := 3200.0       # N along the travel direction so slides don't bleed speed

# Responsiveness (snaking through traffic): how fast the front wheels follow the stick, and a
# yaw assist that turns the car at the rate the steering asks for while the tyres grip, rather
# than waiting for the body to roll and the tyres to build up slip.
const STEER_RATE := 9.0          # rad/s turning in
const STEER_RATE_RETURN := 13.0  # rad/s back to centre / flicking to the other side
const WHEELBASE := 2.66
const STEER_GRIP_USE := 2.6      # share of the tyres' grip a full-lock turn is allowed to ask for
const STEER_MIN_LOCK := 0.07     # rad: never less lock than this at any speed
const YAW_ASSIST := 24000.0      # N*m per rad/s of yaw-rate error
const YAW_ASSIST_MAX := 13000.0

const WHEEL_OFFSETS := [
	Vector3(-0.86, 0.0, -1.38), Vector3(0.86, 0.0, -1.38),   # front L/R
	Vector3(-0.86, 0.0, 1.28), Vector3(0.86, 0.0, 1.28),     # rear L/R
]

# Read by effects / HUD
var wheel_contact := [false, false, false, false]
var wheel_point := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var wheel_normal := [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
var wheel_slip := [0.0, 0.0, 0.0, 0.0]
var is_drifting := false
var handbrake := false
var body_slip := 0.0
var speed_kmh := 0.0

var _wheel_len := [REST_LENGTH, REST_LENGTH, REST_LENGTH, REST_LENGTH]
var _wheel_spin_speed := [0.0, 0.0, 0.0, 0.0]
var _steer := 0.0
var _rear_grip := 1.0
var _force_h := TIRE_FORCE_HEIGHT
var _pivots: Array[Node3D] = []
var _spinners: Array[Node3D] = []
var _shadow: MeshInstance3D
# Where this model's wheels sit (car space, hub height at rest) and how far below the physics
# hub its smaller tyres put their centre.
var _wheel_pos := WHEEL_OFFSETS.duplicate()
var _hub_drop := 0.0
# Cockpit (first-person) view
var cockpit_camera: Camera3D
var horn: Horn
var rocket: Rocket
var terrain                      # set by main; the rocket uses it for its altitude ceiling
# Low invisible "plow" that shoves loose props (rubble, rocks, drums) out of the way. The car's
# own collision box starts 0.68 m up (the wheels are raycasts), so low props would slip under it.
var _plow: AnimatableBody3D
var _plow_shape: BoxShape3D
var _cockpit_fov := 72.0
var _cockpit: Node3D
var windshield: Windshield
# Working rear-view mirror: a second camera renders the view behind into the mirror glass.
var _mirror_pos := Vector3(0, 0.44, -0.3)       # cockpit-local centre of the mirror glass (per model)
const MIRROR_SIZE := Vector2(0.24, 0.055)
const MIRROR_HIDDEN_LAYER := 2                    # render layer the mirror camera skips (front seat backs)
var _mirror: Node3D
var _mirror_vp: SubViewport
var _mirror_cam: Camera3D
var _wheel_spin: Node3D
var _column: Node3D              # steering column pivot: the model's wheel spins in it
var _stack: Node3D               # aftermarket stereo and switches hung under the dash
var _hands: Node3D
# Honk animation: the right hand leaves the rim to press the horn pad, which sinks and lights up.
var _right_hand: Node3D
var _horn_pad: Node3D
var _horn_icon_mat: ShaderMaterial
var _honk := 0.0                 # 0 = hand on the rim, 1 = pressing the pad
# Idle fidgets: now and then (one at a time, with long gaps of just driving in between) the
# right hand leaves the wheel to do ONE small thing: shift gear, press a dash button, adjust
# the mirror. Never the same one twice in a row.
const FIDGETS := ["gear", "buttons", "mirror"]
const FIDGET_REACH := 0.35       # s to move the hand from the wheel to the target (and back)
var _gear_stick: Node3D
var _gear_knob: MeshInstance3D
var _buttons: Array[MeshInstance3D] = []
var _mirror_base: Basis
var _fidget := ""                # current fidget, "" when the hand is on the wheel
var _fidget_t := 0.0
var _fidget_len := 0.0
var _fidget_wait := 10.0         # s until the next one
var _fidget_last := ""
var _fidget_btn := 0             # which button gets pressed this time
var _fidget_reach := 0.0         # how far the hand is off the wheel (0..1), last frame
var _fidget_target := Vector3.ZERO   # smoothed palm target, so switching targets doesn't snap
var _fidget_snap := true
# Stereo: changing the music (E/Q/M/[ ]) sends the right hand to the radio on the centre stack
# to press seek / push or turn the knob, and the radio screen reacts.
const RADIO_REACH := 0.2         # s, quicker than an idle fidget: the player asked for it
const RADIO_HOLD := 0.45
const RADIO_SCREEN_POS := Vector3(0.08, 0.67, -0.425)
const RADIO_SCREEN_W := 0.24
const RADIO_ON_COL := Color(0.25, 0.55, 0.45)
const RADIO_OFF_COL := Color(0.05, 0.08, 0.07)
const RADIO_LIT_COL := Color(0.75, 1.0, 0.85)
var _radio_ctrls := {}           # "prev"/"next"/"knob" -> Node3D on the centre stack
var _radio_ctrl := "next"        # which one this press goes to
var _radio_twist := 0.0          # +1 / -1: wrist turns the knob up / down during the press (0 = plain push)
var _radio_knob: Node3D
var _knob_spin := 0.0
var _knob_spin_to := 0.0
var _radio_screen_mat: ShaderMaterial
var _radio_marquee: MeshInstance3D
var _radio_vol_bar: MeshInstance3D
var _radio_on := false
var _radio_flash := 0.0          # 1 right after a track change, fades out
var _radio_scroll := 0.0
var _radio_vol_show := 0.0       # s left showing the volume bar
var _radio_vol := 0.7
var _radio_vol_disp := 0.7       # animated bar width, eases toward _radio_vol
const FIDGET_GAP := Vector2(12.0, 30.0)    # s of normal driving between fidgets
var _model_glass: Array = []    # the model's own windows: dark from outside, hidden from inside
var _look_yaw := 0.0
var _look_pitch := 0.0
var _reset_to = null
var _reset_yaw := NAN
# Body / model selection
var input_enabled := true
var model_index := 0
var _wheels_root: Node3D
var _model_body: Node3D
var _model_wheel: MeshInstance3D  # the model's steering wheel, in the column
var _build_parent: Node3D        # where _ipart / _icyl put new cockpit pieces
var _collision: CollisionShape3D      # lower body, bumper to bumper
var _box: BoxShape3D
var _cabin_collision: CollisionShape3D
var _cabin_box: BoxShape3D


func _ready() -> void:
	mass = 1200.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, COM_HEIGHT, 0.05)
	can_sleep = false
	collision_layer = 1 | 32         # layer 1 as before, plus layer 6: what the traffic scans for
	collision_mask = 1 | 16          # ground and buildings, plus city traffic (layer 5)
	angular_damp = 1.2
	continuous_cd = true
	_collision = CollisionShape3D.new()
	_box = BoxShape3D.new()
	_collision.shape = _box
	add_child(_collision)
	_cabin_collision = CollisionShape3D.new()
	_cabin_box = BoxShape3D.new()
	_cabin_collision.shape = _cabin_box
	add_child(_cabin_collision)
	_wheels_root = Node3D.new()
	add_child(_wheels_root)
	_build_visuals()
	_build_cockpit()
	horn = Horn.new()
	horn.position = Vector3(0, 0.6, -1.8)   # front bumper
	add_child(horn)
	rocket = Rocket.new()
	add_child(rocket)
	_plow = AnimatableBody3D.new()
	_plow.sync_to_physics = true
	_plow.collision_layer = 4          # layer 3: only props scan it
	_plow.collision_mask = 0
	_plow_shape = BoxShape3D.new()
	var pcs := CollisionShape3D.new()
	pcs.shape = _plow_shape
	_plow.add_child(pcs)
	add_child(_plow)
	set_model(model_index)


## The drivable muscle cars (CarModels.PLAYER): body and interior, spinning wheels, and the
## cockpit pieces (steering wheel, mirror, stereo, glass) fitted to that model's cabin.
func set_model(index: int) -> void:
	model_index = clampi(index, 0, CarModels.PLAYER.size() - 1)
	if _model_body:
		_model_body.queue_free()
	if _model_wheel:
		_model_wheel.queue_free()
	for sp in _spinners:
		for c in sp.get_children():
			c.queue_free()
	var built := CarModels.build_player(model_index)
	_model_body = built["body"]
	add_child(_model_body)
	_model_glass = built["glass"]
	for seat in built["seats"]:
		(seat as MeshInstance3D).layers = MIRROR_HIDDEN_LAYER
	# Wheels: the model's own, spinning and steering on the suspension.
	_hub_drop = WHEEL_RADIUS - float(built["wheel_radius"])
	for i in 4:
		var w: Dictionary = built["wheels"][i]
		var hub: Vector3 = w["hub"]
		_wheel_pos[i] = Vector3(hub.x, 0.0, hub.z)
		var mi := MeshInstance3D.new()
		mi.mesh = w["mesh"]
		mi.transform = w["xform"]
		mi.material_override = w["material"]
		_spinners[i].add_child(mi)
	var size: Vector3 = built["size"]
	rocket.fit(size, CarModels.GROUND_Y)
	# Plow: covers the car's footprint from just above the ground up to the main collision box.
	_plow_shape.size = Vector3(size.x * 0.95, 0.62, size.z * 0.98)
	_plow.position = Vector3(0, CarModels.GROUND_Y + 0.12 + 0.31, 0)
	# Collision, shaped like the car: the lower body bumper to bumper (from 0.4 m off the ground,
	# so bumpers meet bumpers) and the cabin on top, between the windshield and the rear window.
	var g := CarModels.GROUND_Y
	var belt := g + 0.95
	_box.size = Vector3(size.x * 0.92, belt - (g + 0.4), size.z * 0.97)
	_collision.position = Vector3(0, (belt + g + 0.4) * 0.5, 0)
	var front_z := -0.6
	var rear_z := 1.0
	for pane in built["panes"]:
		if pane["name"] == "front":
			front_z = (pane["center"] as Vector3).z
		elif pane["name"] == "rear":
			rear_z = (pane["center"] as Vector3).z
	var roof := g + size.y - 0.02
	_cabin_box.size = Vector3(size.x * 0.75, maxf(roof - belt, 0.2), absf(rear_z - front_z) + 0.3)
	_cabin_collision.position = Vector3(0, (roof + belt) * 0.5, (front_z + rear_z) * 0.5)
	_fit_cockpit(built)
	set_cockpit_view(_cockpit.visible)


func request_reset(pos: Vector3, yaw := NAN) -> void:
	_reset_to = pos
	_reset_yaw = yaw


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _reset_to != null:
		var yaw := global_rotation.y if is_nan(_reset_yaw) else _reset_yaw
		state.transform = Transform3D(Basis(Vector3.UP, yaw), _reset_to)
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		_reset_to = null
		reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var throttle := Input.get_action_strength("throttle")
	var brake := Input.get_action_strength("brake")
	var steer_in := Input.get_axis("steer_right", "steer_left")
	handbrake = Input.is_action_pressed("handbrake")
	horn.enabled = input_enabled
	rocket.enabled = input_enabled
	if not input_enabled:
		throttle = 0.0
		brake = 0.0
		steer_in = 0.0
		handbrake = true

	var b := global_transform.basis
	var up := b.y
	var fwd := -b.z
	var right := b.x
	var vel_local := b.transposed() * linear_velocity
	var fwd_speed := -vel_local.z
	var speed := linear_velocity.length()
	speed_kmh = speed * 3.6

	body_slip = 0.0
	if fwd_speed > 2.0:
		body_slip = atan2(-vel_local.x, fwd_speed)
	is_drifting = fwd_speed > 5.0 and absf(body_slip) > DRIFT_SLIP_ANGLE

	# Steering: less lock at speed, full lock + auto countersteer while sliding.
	var max_steer := lerpf(0.62, 0.38, clampf(fwd_speed / 40.0, 0.0, 1.0))
	# Don't ask for more turn than the tyres can hold: past that the car just pushes wide and the
	# tail steps out. The cap is the lock at which lateral acceleration (v^2 * tan(steer) / wheelbase)
	# reaches what the grip allows, so a full flick turns the car as hard as it can without a slide.
	var grip_g := minf(FRONT_MU, REAR_MU * _rear_grip) * 9.81 * STEER_GRIP_USE
	max_steer = minf(max_steer, maxf(atan(WHEELBASE * grip_g / maxf(fwd_speed * fwd_speed, 1.0)), STEER_MIN_LOCK))
	var target := steer_in * max_steer
	if is_drifting:
		target = clampf(steer_in * 0.62 + body_slip * COUNTERSTEER_ASSIST, -0.8, 0.8)
	# Quick to turn in, quicker still to come back to centre / across to the other side, so you
	# can flick it left-right through traffic.
	var steer_rate := STEER_RATE_RETURN if target * _steer < 0.0 or absf(target) < absf(_steer) else STEER_RATE
	_steer = move_toward(_steer, target, delta * steer_rate)

	# Rear grip: drops fast, recovers gently.
	var grip_target := 1.0
	if handbrake:
		grip_target = HANDBRAKE_GRIP
	elif is_drifting and throttle > 0.3:
		grip_target = DRIFT_GRIP
	elif throttle > 0.7 and absf(steer_in) > 0.9 and fwd_speed > POWER_OVER_SPEED:
		grip_target = POWER_OVER_GRIP
	elif is_drifting:
		grip_target = 0.7
	# Countersteering hard (or having just straightened out) means "exit": grip comes back fast
	# so the tail doesn't swing through into a slide the other way.
	var exiting := not handbrake and (steer_in * body_slip > 0.0 and absf(steer_in) > 0.5 and is_drifting
			or not is_drifting and absf(body_slip) < DRIFT_SLIP_ANGLE and _rear_grip < 0.9 and grip_target == 1.0)
	if exiting:
		grip_target = 1.0
	var rate := 6.0 if grip_target < _rear_grip else (9.0 if exiting else 3.5)
	_rear_grip = move_toward(_rear_grip, grip_target, delta * rate)

	# Floppy body roll when cornering on grip; planted while sliding (blends over ~0.3 s).
	var power_over := throttle > 0.7 and absf(steer_in) > 0.9 and fwd_speed > POWER_OVER_SPEED
	var planted := is_drifting or handbrake or power_over
	_force_h = move_toward(_force_h, DRIFT_FORCE_HEIGHT if planted else TIRE_FORCE_HEIGHT, delta * 1.2)
	var space := get_world_3d().direct_space_state
	var com := global_transform * center_of_mass
	var grounded := 0
	for i in 4:
		var origin: Vector3 = global_transform * WHEEL_OFFSETS[i]
		var q := PhysicsRayQueryParameters3D.create(origin, origin - up * (REST_LENGTH + WHEEL_RADIUS))
		q.exclude = [get_rid()]
		q.collision_mask = 1           # ground and buildings only: drive through/shove loose props
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			wheel_contact[i] = false
			wheel_slip[i] = 0.0
			_wheel_len[i] = REST_LENGTH
			continue
		grounded += 1
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		var dist := origin.distance_to(p) - WHEEL_RADIUS
		_wheel_len[i] = maxf(dist, 0.0)
		var pv := linear_velocity + angular_velocity.cross(origin - com)

		var susp := maxf((REST_LENGTH - dist) * SPRING - up.dot(pv) * DAMPER, 0.0)
		apply_force(up * susp, origin - global_position)

		var is_front := i < 2
		var wf := fwd
		var wr := right
		if is_front:
			wf = fwd.rotated(up, _steer)
			wr = right.rotated(up, _steer)
		wf = (wf - n * wf.dot(n)).normalized()
		wr = (wr - n * wr.dot(n)).normalized()
		var v_long := wf.dot(pv)
		var v_lat := wr.dot(pv)

		var mu := FRONT_MU if is_front else REAR_MU * _rear_grip
		var max_f := susp * mu
		var f_lat := clampf(-v_lat * LAT_STIFFNESS, -max_f, max_f)

		var f_long := -v_long * ROLLING_RESIST
		if not is_front:
			if throttle > 0.0:
				f_long += throttle * ENGINE_FORCE * 0.5 * clampf(1.0 - fwd_speed / MAX_SPEED, 0.0, 1.0)
			if handbrake:
				f_long -= clampf(v_long * 600.0, -HANDBRAKE_FORCE, HANDBRAKE_FORCE)
		if brake > 0.0:
			if fwd_speed > 1.0:
				f_long -= clampf(v_long * 2000.0, -BRAKE_FORCE, BRAKE_FORCE) * brake
			elif not is_front:
				f_long -= brake * ENGINE_FORCE * 0.5 * 0.45 * clampf(1.0 + fwd_speed / REVERSE_SPEED, 0.0, 1.0)

		# Tyre forces act near the contact patch, below the centre of mass, so cornering rolls the body.
		apply_force(wf * f_long + wr * f_lat, (p + up * _force_h) - global_position)

		wheel_contact[i] = true
		wheel_point[i] = p
		wheel_normal[i] = n
		wheel_slip[i] = absf(v_lat)
		_wheel_spin_speed[i] = v_long / WHEEL_RADIUS
		if not is_front and handbrake:
			_wheel_spin_speed[i] = 0.0

	if grounded >= 3 and not is_drifting and not handbrake and fwd_speed > 3.0 and input_enabled:
		var want_rate := fwd_speed * tan(_steer) / WHEELBASE
		var yaw_now := angular_velocity.dot(up)
		apply_torque(up * clampf((want_rate - yaw_now) * YAW_ASSIST, -YAW_ASSIST_MAX, YAW_ASSIST_MAX))
	if grounded < 2:
		is_drifting = false
	elif handbrake and input_enabled and not is_drifting and fwd_speed > 6.0:
		# Handbrake + steer swings the tail out so even a quick tap starts a slide.
		apply_torque(up * steer_in * HANDBRAKE_KICK * clampf(speed / 15.0, 0.0, 1.0))
	if is_drifting:
		# Angle hold: steering sets a target drift angle and a spring yaws the car toward it.
		# `into` = how hard the player steers into the slide (+1) or against it (-1).
		var dir := -signf(body_slip)                 # yaw direction that deepens the slide
		var into := clampf(steer_in * dir, -1.0, 1.0)
		var angle_target := ANGLE_NEUTRAL + (ANGLE_MAX - ANGLE_NEUTRAL) * into if into >= 0.0 else ANGLE_NEUTRAL * (1.0 + into)
		if throttle < 0.2 and not handbrake:
			angle_target = minf(angle_target, absf(body_slip))   # off the throttle: never pull it deeper
		var yaw_rate := angular_velocity.dot(up)
		var err := angle_target - absf(body_slip)
		var k := clampf(speed / 12.0, 0.0, 1.0)
		# Countersteering adds extra yaw damping so the car settles straight instead of
		# swinging through into a slide the other way.
		var damp := ANGLE_HOLD_DAMP * (1.0 + 3.0 * maxf(0.0, -into))
		apply_torque(up * (dir * err * ANGLE_HOLD_TORQUE - yaw_rate * damp) * k)
		# Keep momentum through the slide while on the throttle.
		var flat_v := linear_velocity - up * linear_velocity.dot(up)
		if flat_v.length() > 1.0:
			apply_central_force(flat_v.normalized() * DRIFT_PUSH * throttle * clampf(absf(body_slip) / 0.6, 0.0, 1.0))
		# Stabilizer: pull the nose back toward the direction of travel at big angles,
		# and damp yaw rate so the car doesn't swap ends.
		var excess := smoothstep(SPIN_LIMIT * 0.6, SPIN_LIMIT * 1.3, absf(body_slip))
		apply_torque(up * body_slip * 9000.0 * excess)
		apply_torque(up * -angular_velocity.dot(up) * 2500.0 * excess)

	# Roll rescue: let the car balance on two wheels, but past ROLL_RESCUE_DEG push it back
	# down onto four so it doesn't flip onto its roof.
	var roll := asin(clampf(right.y, -1.0, 1.0))
	var over := absf(roll) - deg_to_rad(ROLL_RESCUE_DEG)
	if over > 0.0 and grounded > 0:
		var roll_rate := angular_velocity.dot(fwd)
		apply_torque(fwd * (signf(roll) * over * ROLL_RESCUE_STRENGTH - roll_rate * 4000.0))
	rocket.step(delta, grounded)
	apply_central_force(-linear_velocity * speed * AIR_DRAG)
	_update_shadow()


func set_cockpit_view(on: bool) -> void:
	_cockpit.visible = on
	rocket.inside = on
	# From inside, the cockpit's dusty glass panes stand in for the model's dark windows.
	for g in _model_glass:
		g.visible = not on
	if on:
		cockpit_camera.make_current()


func _process(delta: float) -> void:
	if _cockpit.visible:
		_update_cockpit(delta)
	_update_glass(delta)
	_update_mirror()
	for i in 4:
		_pivots[i].position = _wheel_pos[i] + Vector3(0, -_wheel_len[i] - _hub_drop, 0)
		if i < 2:
			_pivots[i].rotation.y = _steer
		_spinners[i].rotation.x -= _wheel_spin_speed[i] * delta


func _update_shadow() -> void:
	var sum := Vector3.ZERO
	var nsum := Vector3.ZERO
	var count := 0
	for i in 4:
		if wheel_contact[i]:
			sum += wheel_point[i]
			nsum += wheel_normal[i]
			count += 1
	_shadow.visible = count > 0
	if count == 0:
		return
	var n := (nsum / count).normalized()
	var f := -global_transform.basis.z
	f = (f - n * f.dot(n)).normalized()
	_shadow.global_transform = Transform3D(Basis.looking_at(f, n), sum / count + n * 0.06)


## Wheel pivots (steer) and spinners (roll) that the model's wheels are put into, and the
## blob shadow under the car.
func _build_visuals() -> void:
	for i in 4:
		var pivot := Node3D.new()
		pivot.position = WHEEL_OFFSETS[i] + Vector3(0, -REST_LENGTH, 0)
		_wheels_root.add_child(pivot)
		var spinner := Node3D.new()
		pivot.add_child(spinner)
		_pivots.append(pivot)
		_spinners.append(spinner)

	_shadow = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.6, 5.0)
	_shadow.mesh = plane
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0, 0, 0, 0.55)
	sm.albedo_texture = PS2.blob_texture(16)
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_shadow.material_override = sm
	_shadow.top_level = true
	add_child(_shadow)


# --- Cockpit ------------------------------------------------------------------
# Left-hand drive. The cabin itself is the model's interior (CarModels.build_player); this adds
# the driver's hands, the horn pad, the rear-view mirror, the gear stick,
# an aftermarket stereo under the dash and the dusty glass, all fitted per model in _fit_cockpit.
# Pieces are built in the old cockpit layout and moved into place.

var _eye := Vector3(-0.36, 0.29, 0.09)   # driver's eye, car space (per model)
# Where the stereo block was laid out (its top-front edge), before it is hung under the dash.
const STACK_TOP_FRONT := Vector3(0.08, 0.87, -0.43)


func _build_cockpit() -> void:
	_cockpit = Node3D.new()
	_cockpit.visible = false
	add_child(_cockpit)
	_build_parent = _cockpit
	var trim := Color(0.14, 0.14, 0.15)

	# Aftermarket stereo + switch panel, laid out as a block and hung under the dash later.
	_stack = Node3D.new()
	_cockpit.add_child(_stack)
	_build_parent = _stack
	_ipart(Vector3(0.36, 0.3, 0.1), Vector3(0.08, 0.72, -0.48), trim)
	for k in 3:
		_buttons.append(_ipart(Vector3(0.06, 0.03, 0.02), Vector3(-0.02 + k * 0.1, 0.8, -0.425), Color(0.9, 0.5, 0.15)))
	_build_radio()
	_build_parent = _cockpit

	# Rear-view mirror
	_build_mirror(trim)

	# Gear stick on a pivot at its base so the driver can knock it through the gears.
	_gear_stick = Node3D.new()
	_cockpit.add_child(_gear_stick)
	_ipart(Vector3(0.03, 0.18, 0.03), Vector3(0, 0.09, 0), trim).reparent(_gear_stick, false)
	_gear_knob = _ipart(Vector3(0.06, 0.06, 0.06), Vector3(0, 0.19, 0), Color(0.4, 0.24, 0.12))
	_gear_knob.reparent(_gear_stick, false)

	# Steering column: the model's wheel goes into _wheel_spin (see _fit_cockpit).
	_column = Node3D.new()
	_cockpit.add_child(_column)
	_wheel_spin = Node3D.new()
	_column.add_child(_wheel_spin)
	var hub := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 0.05
	hc.bottom_radius = 0.05
	hc.height = 0.03
	hc.radial_segments = 6
	hub.mesh = hc
	hub.rotation.x = PI * 0.5
	hub.material_override = PS2.material(Color(0.16, 0.16, 0.17))
	# Horn pad on the hub: a raised cap with a little trumpet icon that lights when honking.
	_horn_pad = Node3D.new()
	_horn_pad.position.z = 0.03
	_wheel_spin.add_child(_horn_pad)
	_horn_pad.add_child(hub)
	var cap := MeshInstance3D.new()
	var cap_mesh := BoxMesh.new()
	cap_mesh.size = Vector3(0.09, 0.065, 0.02)
	cap.mesh = cap_mesh
	cap.position = Vector3(0, 0, 0.02)
	cap.material_override = PS2.material(Color(0.1, 0.1, 0.11))
	_horn_pad.add_child(cap)
	_horn_icon_mat = PS2.material(Color(0.35, 0.3, 0.2))
	for part in [[Vector3(0.02, 0.022, 0.006), Vector3(-0.022, 0, 0.032)],    # trumpet body
			[Vector3(0.014, 0.04, 0.006), Vector3(0.0, 0, 0.032)],           # flared bell
			[Vector3(0.006, 0.05, 0.006), Vector3(0.018, 0, 0.032)]]:        # sound line
		var icon := MeshInstance3D.new()
		var ib := BoxMesh.new()
		ib.size = part[0]
		icon.mesh = ib
		icon.position = part[1]
		icon.material_override = _horn_icon_mat
		_horn_pad.add_child(icon)
	var skin := PS2.material(Color(0.72, 0.5, 0.36))
	var thobe := PS2.material(Color(0.95, 0.95, 0.93))
	# Hands follow the wheel only partly so the arms don't swing through the cabin.
	_hands = Node3D.new()
	_hands.scale = Vector3.ONE * 0.8      # sized for the muscle car's slimmer wheel
	_column.add_child(_hands)
	for sx in [-1.0, 1.0]:
		var hand := Node3D.new()
		hand.position = Vector3(sx * 0.165, 0.05, 0.03)
		hand.rotation.z = sx * -0.5
		_hands.add_child(hand)
		if sx > 0.0:
			_right_hand = hand
		# [mesh size, position, material, capsule?]: palm, four curled fingers, thumb, wrist, rounded sleeve.
		var parts := []
		parts.append([Vector3(0.075, 0.09, 0.035), Vector3.ZERO, skin, false])                         # palm
		for k in 4:
			var fx := (float(k) - 1.5) * 0.019
			parts.append([Vector3(0.017, 0.016, 0.055), Vector3(fx, 0.045, -0.02), skin, false])    # finger over the rim
			parts.append([Vector3(0.016, 0.05, 0.016), Vector3(fx, 0.07, -0.045), skin, false])     # fingertip curling round
		parts.append([Vector3(0.022, 0.04, 0.025), Vector3(sx * -0.045, 0.0, -0.02), skin, false])  # thumb
		parts.append([Vector3(0.05, 0.05, 0.1), Vector3(sx * 0.01, -0.05, 0.07), skin, false])      # wrist
		parts.append([Vector3(0.07, 0.07, 0.24), Vector3(sx * 0.02, -0.075, 0.25), thobe, true])     # sleeve
		for part in parts:
			var m := MeshInstance3D.new()
			if part[3]:
				var cm := CapsuleMesh.new()
				cm.radius = part[0].x * 0.5
				cm.height = part[0].z
				m.mesh = cm
				m.rotation.x = deg_to_rad(90.0) + 0.35
			else:
				var b := BoxMesh.new()
				b.size = part[0]
				m.mesh = b
				m.rotation.x = 0.35
			m.position = part[1]
			m.material_override = part[2]
			hand.add_child(m)

	cockpit_camera = Camera3D.new()
	cockpit_camera.position = _eye
	cockpit_camera.rotation.x = deg_to_rad(-6)
	cockpit_camera.fov = 72.0
	cockpit_camera.near = 0.04
	cockpit_camera.far = 5000.0
	add_child(cockpit_camera)


## Fit the driver's pieces to this model's cabin: eye, steering wheel and column, mirror and
## the stereo under the dash, gear stick on the tunnel, and the glass dust panes.
func _fit_cockpit(built: Dictionary) -> void:
	var a: Dictionary = built["anchors"]
	_eye = a["eye"]
	cockpit_camera.position = _eye
	# Column: origin at the rim centre, local +Z toward the driver, tilted like the model's wheel.
	_column.transform = Transform3D(Basis(Vector3.RIGHT, a["wheel_tilt"]), a["wheel_centre"])
	var sw: Dictionary = built["steering"]
	_model_wheel = MeshInstance3D.new()
	_model_wheel.mesh = sw["mesh"]
	_model_wheel.material_override = sw["material"]
	_model_wheel.transform = _column.transform.affine_inverse() * (sw["xform"] as Transform3D)
	_wheel_spin.add_child(_model_wheel)
	# Mirror under the top of the windshield, angled to bounce the driver's view out the back.
	_mirror_pos = a["mirror"]
	_aim_mirror()
	# Stereo: hang the block's top-front edge from the dash's lower edge, just right of centre.
	var face: Vector3 = a["dash_face"]
	_stack.position = Vector3(face.x + 0.02, face.y - 0.01, face.z + 0.02) - STACK_TOP_FRONT
	# Gear stick on the transmission tunnel, between the front seats.
	_gear_stick.position = Vector3(0.0, float(a["floor_y"]) + 0.12, _eye.z - 0.45)
	# Glass: rebuilt for this model's windows.
	if windshield:
		windshield.queue_free()
	windshield = Windshield.new()
	windshield.panes = built["panes"]
	_cockpit.add_child(windshield)


## Honk: the right hand slides from the rim to the middle of the wheel and thumps the horn pad,
## which sinks a little and lights its horn icon; it goes back to the rim when you let go.
func _animate_honk(delta: float) -> void:
	var honking := horn.is_honking()
	# Quick to reach for the horn, a bit slower to settle back on the rim.
	_honk = move_toward(_honk, 1.0 if honking else 0.0, delta * (9.0 if honking else 5.0))
	var t := _honk * _honk * (3.0 - 2.0 * _honk)          # smoothstep
	# Rim pose (from _build_cockpit) -> palm flat on the pad, pushing in toward the wheel.
	var push := 0.012 if honking and _honk > 0.95 else 0.0
	var rim_pos := Vector3(0.165, 0.05, 0.03)
	var pad_pos := Vector3(0.03, -0.005, 0.07 - push)
	_right_hand.position = rim_pos.lerp(pad_pos, t) + Vector3(0, 0.03 * sin(t * PI), 0.04 * sin(t * PI))
	_right_hand.rotation.z = lerpf(-0.5, 0.15, t)
	_right_hand.rotation.x = lerpf(0.0, 0.7, t)     # forearm angles down, out of the way
	_horn_pad.position.z = -0.012 * t if honking else -0.012 * t * 0.5
	_horn_icon_mat.set_shader_parameter("tint", Color(0.35, 0.3, 0.2).lerp(Color(1.0, 0.75, 0.2), t))


## Desert dust settles on the windows while driving on sand: a little all the time, a lot
## while sliding (your own tyres throw it up) or blasting the rockets near the ground.
## X wipes it off. Runs in every view so the glass is dusty when you climb back in.
const DUST_CRUISE := 0.006       # per second at ~70 km/h on the sand
const DUST_SLIDE := 0.06         # per second while drifting / handbraking
const DUST_ROCKET := 0.05        # per second firing the rockets close to the ground


func _update_glass(delta: float) -> void:
	if input_enabled and Input.is_action_just_pressed("wipe"):
		windshield.wipe()
	var gp := global_position
	var grounded: bool = wheel_contact[2] or wheel_contact[3]
	var in_pond := Vector2(gp.x, gp.z).distance_to(Terrain.OASIS) < Terrain.POND_R + 4.0
	var rate := 0.0
	if grounded and not in_pond:
		rate += DUST_CRUISE * clampf(speed_kmh / 70.0, 0.0, 1.5)
		if is_drifting or (handbrake and speed_kmh > 15.0):
			rate += DUST_SLIDE
	if rocket.firing and terrain and gp.y - terrain.height_at(gp.x, gp.z) < 4.0 and not in_pond:
		rate += DUST_ROCKET
	windshield.tick(delta, rate, _cockpit.visible)


## Idle fidgets for the in-car view. Runs after _animate_honk (which puts the hand on the rim
## or the horn pad) and, while a fidget plays, takes the right hand off the wheel instead.
func _animate_fidget(delta: float) -> void:
	var busy := horn.is_honking() or _honk > 0.01 or not input_enabled
	if _fidget != "radio":
		busy = busy or absf(_steer) > 0.25 or is_drifting
	if _fidget == "":
		_fidget_wait -= delta
		if _fidget_wait <= 0.0 and not busy:
			var choices := FIDGETS.filter(func(x): return x != _fidget_last)
			_fidget = choices[randi() % choices.size()]
			_fidget_last = _fidget
			_fidget_t = 0.0
			_fidget_len = {"gear": 1.6, "buttons": 1.4, "mirror": 1.8}[_fidget]
			_fidget_btn = randi() % 3
			_fidget_snap = true
		elif _fidget_wait <= 0.0:
			_fidget_wait = 1.0                       # busy: try again shortly
		return
	_fidget_t += delta
	# Cut the fidget short (hand back to the wheel) if the player needs it.
	var rt := RADIO_REACH if _fidget == "radio" else FIDGET_REACH
	if busy and _fidget_t < _fidget_len - rt:
		_fidget_t = _fidget_len - rt
	var t := _fidget_t
	var hold := t - rt                                # time spent at the target
	var act_len := _fidget_len - 2.0 * rt
	var reach := smoothstep(0.0, rt, t) * (1.0 - smoothstep(_fidget_len - rt, _fidget_len, t))
	_fidget_reach = reach
	var target := Vector3.ZERO                        # cockpit-local point for the palm
	var press := 0.0
	var roll := 0.0                                   # wrist twist (hand's local Y)
	match _fidget:
		"gear":
			# One shift: knock the stick forward into the next gear.
			var k := clampf(hold / act_len, 0.0, 1.0)
			var throw := -0.32 if k > 0.3 else 0.0
			_gear_stick.rotation.x = lerp_angle(_gear_stick.rotation.x, throw * reach, 1.0 - exp(-18.0 * delta))
			target = _gear_stick.position + _gear_stick.basis * Vector3(0, 0.2, 0) + Vector3(0, 0.02, 0.03)
		"buttons":
			# One press of one button.
			var k := clampf(hold / act_len, 0.0, 1.0)
			var which: int = _fidget_btn
			var b := _buttons[which]
			press = smoothstep(0.25, 0.4, k) * (1.0 - smoothstep(0.65, 0.8, k)) * reach
			target = _stack.position + b.position + Vector3(0, 0.01, 0.05 - 0.035 * press)
			for i in _buttons.size():
				var lit := press if i == which else 0.0
				_buttons[i].position.z = -0.425 - 0.008 * lit
				(_buttons[i].material_override as ShaderMaterial).set_shader_parameter("tint",
						Color(0.9, 0.5, 0.15).lerp(Color(1.0, 0.95, 0.6), lit))
		"mirror":
			var k := clampf(hold / act_len, 0.0, 1.0)
			# One adjustment: nudge it over and settle it back (a single smooth push).
			var wiggle := sin(k * PI) * 0.06 * reach
			_mirror.basis = _mirror_base.rotated(Vector3.UP, wiggle).rotated(Vector3.RIGHT, wiggle * 0.4)
			target = _mirror_pos + Vector3(0.1, -0.02, 0.06)
		"radio":
			# Jab a seek button, or push / twist the knob. Repeat presses restart the hold.
			var k := clampf(hold / act_len, 0.0, 1.0)
			press = smoothstep(0.1, 0.3, k) * (1.0 - smoothstep(0.6, 0.9, k)) * reach
			var c: Node3D = _radio_ctrls[_radio_ctrl]
			if _radio_ctrl == "knob" and _radio_twist != 0.0:
				# Grip the knob and turn it: the hand rests on it, the wrist rolls with the knob.
				target = _stack.position + c.position + Vector3(0, 0.012, 0.045)
				roll = _radio_twist * 0.55 * sin(clampf((k - 0.1) / 0.8, 0.0, 1.0) * PI)
				press = 0.0
			else:
				target = _stack.position + c.position + Vector3(0, 0.012, 0.05 - 0.03 * press)
			for key in _radio_ctrls:
				var n: Node3D = _radio_ctrls[key]
				n.position.z = n.get_meta("rest_z") - (0.006 * press if key == _radio_ctrl else 0.0)
	# Blend the hand from wherever _animate_honk left it (on the rim) to the target.
	if _fidget_snap:
		_fidget_target = target
		_fidget_snap = false
	else:
		_fidget_target = _fidget_target.lerp(target, 1.0 - exp(-20.0 * delta))
	var target_local := _hands.to_local(_cockpit.to_global(_fidget_target))
	_right_hand.position = _right_hand.position.lerp(target_local, reach)
	_right_hand.rotation.z = lerpf(_right_hand.rotation.z, 0.2, reach)
	_right_hand.rotation.x = lerpf(_right_hand.rotation.x, 0.9, reach)
	_right_hand.rotation.y = roll * reach
	if _fidget_t >= _fidget_len:
		_fidget = ""
		_fidget_reach = 0.0
		_right_hand.rotation.y = 0.0
		_fidget_wait = randf_range(FIDGET_GAP.x, FIDGET_GAP.y)
		_reset_fidget_props()


## Put everything a fidget may have moved back where it rests.
func _reset_fidget_props() -> void:
	_gear_stick.rotation.x = 0.0
	_mirror.basis = _mirror_base
	for b in _buttons:
		b.position.z = -0.425
		(b.material_override as ShaderMaterial).set_shader_parameter("tint", Color(0.9, 0.5, 0.15))
	for key in _radio_ctrls:
		var n: Node3D = _radio_ctrls[key]
		n.position.z = n.get_meta("rest_z")


# --- Stereo -------------------------------------------------------------------

## Radio face on the centre stack: the screen, a seek button either side of a volume/power knob.
func _build_radio() -> void:
	var screen := _ipart(Vector3(RADIO_SCREEN_W, 0.1, 0.02), RADIO_SCREEN_POS, RADIO_OFF_COL)
	_radio_screen_mat = screen.material_override as ShaderMaterial
	var face_z := RADIO_SCREEN_POS.z + 0.012
	# Scrolling "song title" block, and a volume bar that replaces it for a moment.
	_radio_marquee = _ipart(Vector3(0.06, 0.016, 0.004), Vector3(RADIO_SCREEN_POS.x, RADIO_SCREEN_POS.y + 0.015, face_z), RADIO_LIT_COL)
	_radio_vol_bar = _ipart(Vector3(RADIO_SCREEN_W - 0.04, 0.014, 0.004), Vector3(RADIO_SCREEN_POS.x, RADIO_SCREEN_POS.y - 0.02, face_z), RADIO_LIT_COL)
	_radio_marquee.visible = false
	_radio_vol_bar.visible = false
	var y := 0.595
	for side in [["prev", -0.08], ["next", 0.08]]:
		var b := _ipart(Vector3(0.045, 0.025, 0.02), Vector3(RADIO_SCREEN_POS.x + side[1], y, -0.425), Color(0.32, 0.32, 0.34))
		b.set_meta("rest_z", b.position.z)
		_radio_ctrls[side[0]] = b
	# Knob: a pivot facing the driver (spins about Z) holding the cylinder and a white notch.
	_radio_knob = Node3D.new()
	_radio_knob.position = Vector3(RADIO_SCREEN_POS.x, y, -0.418)
	_radio_knob.set_meta("rest_z", _radio_knob.position.z)
	_build_parent.add_child(_radio_knob)
	var knob := _icyl(0.022, 0.03, Vector3.ZERO, Color(0.1, 0.1, 0.11), Vector3(PI * 0.5, 0, 0), 8)
	knob.reparent(_radio_knob, false)
	var notch := _ipart(Vector3(0.005, 0.012, 0.004), Vector3(0, 0.012, 0.016), Color(0.9, 0.9, 0.85))
	notch.reparent(_radio_knob, false)
	_radio_ctrls["knob"] = _radio_knob


## The player pressed a stereo key: "next", "prev", "power", "vol_up" or "vol_down".
func radio_press(kind: String) -> void:
	if kind == "vol_up":
		_knob_spin_to -= 0.45                    # clockwise, seen from the seat
	elif kind == "vol_down":
		_knob_spin_to += 0.45
	if not _cockpit.visible:
		return
	_radio_ctrl = kind if kind in ["next", "prev"] else "knob"
	_radio_twist = 1.0 if kind == "vol_up" else (-1.0 if kind == "vol_down" else 0.0)
	var press_len := 2.0 * RADIO_REACH + RADIO_HOLD
	if _fidget == "radio":
		if _fidget_t > _fidget_len - RADIO_REACH:
			_fidget_t = _fidget_len - _fidget_t   # on the way back: turn around
		elif _fidget_t > RADIO_REACH:
			_fidget_t = RADIO_REACH                # already there: press again
	else:
		if _fidget != "":
			# Abandon the idle fidget; carry on from where the hand already is.
			_reset_fidget_props()
			_fidget_t = _fidget_reach * RADIO_REACH
		else:
			_fidget_t = 0.0
			_fidget_snap = true
		_fidget = "radio"
	_fidget_len = press_len


func radio_show_track() -> void:
	_radio_flash = 1.0
	_radio_scroll = 0.0


func radio_show_power(on: bool) -> void:
	_radio_on = on
	_radio_flash = 1.0 if on else 0.0
	_radio_scroll = 0.0


func radio_show_volume(level: int, max_level: int) -> void:
	_radio_vol = level / float(max_level)
	_radio_vol_show = 1.5


func _update_radio(delta: float) -> void:
	_knob_spin = lerpf(_knob_spin, _knob_spin_to, 1.0 - exp(-14.0 * delta))
	_radio_knob.rotation.z = _knob_spin
	_radio_flash = move_toward(_radio_flash, 0.0, delta * 2.5)
	_radio_vol_show = maxf(_radio_vol_show - delta, 0.0)
	var base := RADIO_ON_COL if _radio_on else RADIO_OFF_COL
	# Track change: the screen blinks off, then glows bright and settles.
	var blink := 0.3 if _radio_flash > 0.85 else 1.0
	_radio_screen_mat.set_shader_parameter("tint", base.lerp(RADIO_LIT_COL, _radio_flash * _radio_flash) * blink)
	var showing_vol := _radio_vol_show > 0.0
	_radio_vol_bar.visible = showing_vol
	if showing_vol:
		var w := RADIO_SCREEN_W - 0.04
		_radio_vol_disp = lerpf(_radio_vol_disp, _radio_vol, 1.0 - exp(-14.0 * delta))
		var s := maxf(_radio_vol_disp, 0.02)
		_radio_vol_bar.scale.x = s
		_radio_vol_bar.position.x = RADIO_SCREEN_POS.x - w * 0.5 + w * s * 0.5
	# Song title scrolling across the display while it plays.
	_radio_marquee.visible = _radio_on and _radio_flash < 0.85
	if _radio_marquee.visible:
		_radio_scroll = fmod(_radio_scroll + delta * 0.35, 1.0)
		var span := RADIO_SCREEN_W - 0.06 - 0.02
		_radio_marquee.position.x = RADIO_SCREEN_POS.x - span * 0.5 + span * _radio_scroll


## Rear-view mirror: housing + glass, angled toward the driver. The glass shows a SubViewport
## rendered by a camera placed where the driver's line of sight bounces off the mirror.
func _build_mirror(trim: Color) -> void:
	_mirror = Node3D.new()
	_cockpit.add_child(_mirror)
	_aim_mirror()
	var housing := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.27, 0.075, 0.03)
	housing.mesh = hb
	housing.position.z = -0.016
	housing.material_override = PS2.material(trim)
	_mirror.add_child(housing)
	# Low-res, like everything else on a PS2.
	_mirror_vp = SubViewport.new()
	_mirror_vp.size = Vector2i(176, 40)
	_mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mirror_vp.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_mirror_vp)
	_mirror_cam = Camera3D.new()
	_mirror_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_mirror_cam.fov = 17.0
	_mirror_cam.near = 0.05
	_mirror_cam.far = 3000.0
	_mirror_cam.cull_mask = 0xFFFFF & ~MIRROR_HIDDEN_LAYER
	_mirror_vp.add_child(_mirror_cam)
	var glass := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = MIRROR_SIZE
	glass.mesh = q
	glass.position.z = 0.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _mirror_vp.get_texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.albedo_color = Color(0.92, 0.95, 1.0)     # a touch of cool mirror tint
	# Mirror image: flip left-right.
	m.uv1_scale = Vector3(-1, 1, 1)
	m.uv1_offset = Vector3(1, 0, 0)
	glass.material_override = m
	_mirror.add_child(glass)


## Place the mirror at _mirror_pos and angle it like a real one: its normal bisects "toward the
## driver's eye" and "out the rear window", so the line of sight bounces straight back.
func _aim_mirror() -> void:
	_mirror.position = _mirror_pos
	var to_eye := (_eye - _mirror_pos).normalized()
	var to_back := Vector3(0, 0.03, 1).normalized()
	var n := (to_eye + to_back).normalized()
	_mirror.basis = Basis.looking_at(-n, Vector3.UP)      # looking_at points -Z at the target: +Z = n
	_mirror_base = _mirror.basis


## Aim the mirror camera: reflect the driver's view ray off the mirror plane.
func _update_mirror() -> void:
	var live := _cockpit.visible
	_mirror_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_DISABLED
	if not live:
		return
	var mx := _mirror.global_transform
	var n := mx.basis.z.normalized()                       # glass normal, toward the driver
	var eye := cockpit_camera.global_position
	var incoming := (mx.origin - eye).normalized()
	var out := incoming - 2.0 * incoming.dot(n) * n         # bounce off the glass
	var up := global_transform.basis.y
	_mirror_cam.global_transform = Transform3D(Basis.looking_at(out, up), mx.origin - n * 0.02)


func _update_cockpit(delta: float) -> void:
	_wheel_spin.rotation.z = _steer * 2.0
	_hands.rotation.z = _steer * 0.6
	_animate_honk(delta)
	_animate_fidget(delta)
	_update_radio(delta)
	# Look slightly into the slide, like a driver checking where they're going.
	# Arrow keys look around the cabin.
	_look_yaw = clampf(_look_yaw + Input.get_axis("cam_right", "cam_left") * 1.8 * delta, -1.9, 1.9)
	_look_pitch = clampf(_look_pitch + Input.get_axis("cam_down", "cam_up") * 1.2 * delta, -0.5, 0.6)
	cockpit_camera.rotation.y = lerp_angle(cockpit_camera.rotation.y, body_slip * 0.45 + _look_yaw, 1.0 - exp(-6.0 * delta))
	cockpit_camera.rotation.x = deg_to_rad(-6) + _look_pitch
	# +/- zooms the driver's view (narrower FOV = zoomed in).
	_cockpit_fov = clampf(_cockpit_fov + Input.get_axis("zoom_in", "zoom_out") * 35.0 * delta, 15.0, 110.0)
	cockpit_camera.fov = lerpf(cockpit_camera.fov, _cockpit_fov, 1.0 - exp(-10.0 * delta))


## Two-finger swipe look-around in the cockpit (radians), same limits as the arrow keys.
func add_look(d_yaw: float, d_pitch: float) -> void:
	_look_yaw = clampf(_look_yaw + d_yaw, -1.9, 1.9)
	_look_pitch = clampf(_look_pitch + d_pitch, -0.5, 0.6)


func _ipart(size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = PS2.material(col)
	_build_parent.add_child(mi)
	return mi


func _icyl(radius: float, length: float, pos: Vector3, col: Color, rot: Vector3, segments: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = PS2.material(col)
	_build_parent.add_child(mi)
	return mi


