extends GdUnitTestSuite
## LocalDocumentStore keeps each store in its own user:// JSON file.
## user:// is private to each suite under scripts/godot-test. Tests may not
## name the store's files (scripts/checks/godot-safe-api), so they go through
## the store: a fresh store reading the document back proves it is on disk.


func test_local_document_store_round_trips_user_file() -> void:
	var store: LocalDocumentStore = LocalDocumentStore.new(LocalDocumentStore.Slot.SCOREBOARD)
	var other: LocalDocumentStore = LocalDocumentStore.new(LocalDocumentStore.Slot.SETTINGS)
	var document: Dictionary = {"version": 1, "entries": [{"initials": "AAA", "score": 10}]}
	var wrote: bool = store.write_document(document)
	var read_back: Dictionary = (
		LocalDocumentStore.new(LocalDocumentStore.Slot.SCOREBOARD).read_document()
	)
	var _wrote: GdUnitAssert = assert_bool(wrote).is_true()
	var _same: GdUnitAssert = assert_str(JSON.stringify(read_back)).is_equal(
		JSON.stringify({"version": 1.0, "entries": [{"initials": "AAA", "score": 10.0}]})
	)
	var _separate_file: GdUnitAssert = assert_dict(other.read_document()).is_empty()


func test_local_document_store_reads_missing_or_corrupt_as_empty() -> void:
	var corrupt: Dictionary = LocalDocumentStore.parse_document("[not json")
	var not_object: Dictionary = LocalDocumentStore.parse_document("[1, 2]")
	var an_object: Dictionary = LocalDocumentStore.parse_document('{"a": 1}')
	var missing: Dictionary = (
		LocalDocumentStore.new(LocalDocumentStore.Slot.TUTORIAL).read_document()
	)
	var _corrupt: GdUnitAssert = assert_dict(corrupt).is_empty()
	var _not_object: GdUnitAssert = assert_dict(not_object).is_empty()
	var _missing: GdUnitAssert = assert_dict(missing).is_empty()
	var _object: GdUnitAssert = assert_dict(an_object).has_size(1)
