extends SceneTree
## Headless tests for the simulation.
## Run: godot --headless --path . --script res://tests/run_tests.gd

const Simulation = preload("res://src/sim/simulation.gd")
const ContentDB = preload("res://src/sim/content_db.gd")

var failures := 0
var checks := 0


func _init() -> void:
	var tests := [
		"test_data_loads",
		"test_inflation_uses_cpi",
		"test_new_game_start",
		"test_make_and_release_a_game",
		"test_hiring_respects_garage_size",
		"test_research_unlocks",
		"test_save_and_load_round_trip",
		"test_same_seed_same_run",
		"test_bankruptcy",
	]
	for t in tests:
		var before := failures
		call(t)
		print(("PASS  " if failures == before else "FAIL  ") + t)
	print("\n%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("   failed: " + msg)


func make_sim(seed_value := 42) -> Simulation:
	var sim := Simulation.new()
	sim.new_game("Test Studio", seed_value)
	return sim


## Plays one game from plan to release with an even effort split.
func play_one_game(sim: Simulation, topic := "space", genre := "action", platform := "coinvault") -> Dictionary:
	var err := sim.start_project("Test Game", topic, genre, platform, "small")
	check(err == "", "start_project: " + err)
	var guard := 0
	while sim.state.awaiting != "release" and guard < 100:
		if sim.state.awaiting == "effort":
			check(sim.set_effort([1, 1, 1]) == "", "set_effort")
		sim.advance_week()
		guard += 1
	check(guard < 100, "game finished in time")
	return sim.release(0)


func test_data_loads() -> void:
	var db := ContentDB.new()
	check(db.load_dir("res://data"), "data dir loads")
	check(db.topics.size() >= 8, "at least 8 topics")
	check(db.genres.size() >= 6, "at least 6 genres")
	check(db.platforms.size() >= 2, "platforms")
	check(db.outlets.size() == 4, "four outlets")
	for t in db.topics:
		for g in db.genres:
			check(t.match.has(g.id), "%s has a match for %s" % [t.id, g.id])
	for p in db.platforms:
		for g in db.genres:
			check(p.fit.has(g.id), "%s has a fit for %s" % [p.id, g.id])


func test_inflation_uses_cpi() -> void:
	var db := ContentDB.new()
	db.load_dir("res://data")
	check(is_equal_approx(db.inflation(1972), 1.0), "1972 is the base year")
	# BLS CPI-U annual averages: 1972 = 41.8, 2000 = 172.2
	check(abs(db.inflation(2000) - 172.2 / 41.817) < 0.01, "2000 inflation from CPI")
	check(db.inflation(1990) > db.inflation(1980), "prices rise over time")
	check(db.inflation(3000) == db.inflation(2026), "clamps after the last year")


func test_new_game_start() -> void:
	var sim := make_sim()
	check(sim.year() == 1972, "starts in 1972")
	check(sim.state.staff.size() == 1, "founder only")
	check(sim.available_platforms().has("coinvault"), "arcade available at start")
	check(not sim.available_platforms().has("hearthbox"), "home console not out yet")
	check(not sim.available_genres().has("rpg"), "RPG locked at start")


func test_make_and_release_a_game() -> void:
	var sim := make_sim()
	var cash_before: float = sim.state.cash
	var result := play_one_game(sim)
	check(not result.has("error"), "release works")
	var game: Dictionary = result.game
	check(game.score >= 1 and game.score <= 10, "score in range")
	check(game.reviews.size() == 4, "four reviews")
	check(game.breakdown.size() >= 6, "score breakdown shown")
	check(sim.state.ips.size() == 1, "release creates an IP")
	check(sim.state.rp > 0, "earns research points")
	for i in 30:
		sim.advance_week()
	check(sim.state.games[0].units > 0, "game sells")
	check(sim.state.games[0].week == 26, "sales run 26 weeks")
	check(sim.state.cash != cash_before, "money moved")
	check(sim.state.known.has("space/action"), "studio learns the match")


func test_hiring_respects_garage_size() -> void:
	var sim := make_sim()
	sim.state.cash = 100000.0
	for i in 2:
		var c: Dictionary = sim.state.candidates[0]
		check(sim.hire(int(c.id)) == "", "hire %d" % i)
	check(sim.state.staff.size() == 3, "founder plus two")
	var c2: Dictionary = sim.state.candidates[0]
	check(sim.hire(int(c2.id)) != "", "garage full")
	check(sim.fire(int(sim.state.staff[0].id)) != "", "can't fire founder")
	check(sim.fire(int(sim.state.staff[1].id)) == "", "fire a hire")


func test_research_unlocks() -> void:
	var sim := make_sim()
	check(not sim.available_topics().has("dinosaurs"), "locked topic")
	check(sim.buy_research("topics_1") != "", "can't afford yet")
	sim.state.rp = 100.0
	check(sim.buy_research("topics_1") == "", "buy research")
	check(sim.available_topics().has("dinosaurs"), "topic unlocked")
	check(sim.buy_research("topics_1") != "", "can't buy twice")


func test_save_and_load_round_trip() -> void:
	var sim := make_sim()
	play_one_game(sim)
	for i in 5:
		sim.advance_week()
	var text := sim.to_save()
	var sim2 := Simulation.new()
	check(sim2.from_save(text) == "", "load works")
	check(sim2.date_text() == sim.date_text(), "same date")
	check(abs(float(sim2.state.cash) - float(sim.state.cash)) < 0.01, "same cash")
	# Both keep going identically after loading
	for i in 20:
		sim.advance_week()
		sim2.advance_week()
	check(abs(float(sim2.state.cash) - float(sim.state.cash)) < 0.01, "same cash after 20 more weeks")
	check(sim2.state.games[0].units == sim.state.games[0].units, "same sales after loading")


func test_same_seed_same_run() -> void:
	var a := make_sim(7)
	var b := make_sim(7)
	var ra := play_one_game(a)
	var rb := play_one_game(b)
	check(ra.game.score == rb.game.score, "same seed gives same score")


func test_bankruptcy() -> void:
	var sim := make_sim()
	sim.state.cash = -1.0
	var guard := 0
	while not sim.state.game_over and guard < 30:
		sim.advance_week()
		guard += 1
	check(sim.state.game_over, "studio closes after months in the red")
	check(guard <= 20, "within about four months")
