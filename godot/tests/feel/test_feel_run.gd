extends GdUnitTestSuite
## FeelRun (#140) measures "on screen" in the view a player sees: the shipped
## landscape window (1280x720), whatever the root window is (640x640 when
## headless, as here).

## The shipped window's aspect (project.godot's window override).
const LANDSCAPE: float = 16.0 / 9.0
## How far inside and outside each edge the probe points sit (share of the
## half extent).
const INSIDE: float = 0.98
const OUTSIDE: float = 1.02

## The view the test plays in; the scene runner does not free a node it was
## handed, so after_test does.
var _view: SubViewportContainer


func after_test() -> void:
	if _view != null:
		_view.free()
	_view = null


func test_feel_run_views_the_shipped_landscape() -> void:
	var run: FeelRun = FeelRun.new(1, 8484)
	_view = run.build()
	var _runner: GdUnitSceneRunner = scene_runner(_view)
	for _frame: int in range(3):
		await await_idle_frame()
	var camera: Camera3D = FeelProbe.new(run.main).camera()
	var at: Vector3 = camera.global_position
	# The rig frames the play plane (z = 0) from the landscape distance.
	var landscape_distance: float = CameraRig.distance_for_aspect(LANDSCAPE)
	var _distance: GdUnitAssert = assert_float(at.z).is_equal_approx(landscape_distance, 0.001)
	var half: Vector2 = CameraRig.visible_half_extents(at.z, LANDSCAPE, camera.fov)
	# About 34.9 x 19.6 units either side: the shipped view, not a square one.
	var _wide: GdUnitAssert = assert_float(half.x).is_equal_approx(34.9, 0.1)
	for side: float in [-1.0, 1.0]:
		var x_in: Vector3 = Vector3(at.x + side * half.x * INSIDE, at.y, 0.0)
		var x_out: Vector3 = Vector3(at.x + side * half.x * OUTSIDE, at.y, 0.0)
		var y_in: Vector3 = Vector3(at.x, at.y + side * half.y * INSIDE, 0.0)
		var y_out: Vector3 = Vector3(at.x, at.y + side * half.y * OUTSIDE, 0.0)
		var _x_in: GdUnitAssert = assert_bool(camera.is_position_in_frustum(x_in)).is_true()
		var _x_out: GdUnitAssert = assert_bool(camera.is_position_in_frustum(x_out)).is_false()
		var _y_in: GdUnitAssert = assert_bool(camera.is_position_in_frustum(y_in)).is_true()
		var _y_out: GdUnitAssert = assert_bool(camera.is_position_in_frustum(y_out)).is_false()
