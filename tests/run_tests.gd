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
		"test_jobs_change_output",
		"test_research_job_earns_points",
		"test_polish_job_fixes_bugs",
		"test_office_unlock_and_two_studios",
		"test_office_floors",
		"test_furniture_placement",
		"test_desks_limit_hiring",
		"test_computers_upgrade_by_era",
		"test_v1_save_migrates",
		"test_rooms_set_jobs",
		"test_walls_and_doors",
		"test_wall_items_need_a_wall",
		"test_awards",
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
	while sim.awaiting() != "release" and guard < 100:
		if sim.awaiting() == "effort":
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


func test_jobs_change_output() -> void:
	var sim := make_sim()
	var st := sim.studio()
	var founder: Dictionary = sim.state.staff[0]
	var both := sim._team_output(st)
	check(both.design > 0 and both.tech > 0, "Design & Tech gives both kinds of points")
	check(sim.set_job(int(founder.id), "design") == "", "set job")
	var d := sim._team_output(st)
	check(d.tech == 0.0 and d.design > both.design, "a designer makes only design points, more of them")
	check(sim.set_job(int(founder.id), "juggling") != "", "unknown job refused")
	sim.set_job(int(founder.id), "research")
	var r := sim._team_output(st)
	check(r.design == 0.0 and r.tech == 0.0, "a researcher adds nothing to the game")


func test_research_job_earns_points() -> void:
	var sim := make_sim()
	sim.set_job(int(sim.state.staff[0].id), "research")
	var before: float = sim.state.rp
	for i in 4:
		sim.advance_week()
	check(float(sim.state.rp) > before, "research job earns points every week")


func test_polish_job_fixes_bugs() -> void:
	var sim := make_sim()
	sim.state.cash = 100000.0
	sim.hire(int(sim.state.candidates[0].id))
	var helper: Dictionary = sim.state.staff[1]
	var st := sim.studio()
	sim.start_project("Bugs", "space", "action", "coinvault", "small")
	sim.set_effort([1, 1, 1])
	sim.set_job(int(helper.id), "tech")
	sim.state.studios[0].project.bugs = 50.0
	check(sim._bug_fixing(st, false) == 0.0, "nobody fixes bugs mid-development without a polisher")
	sim.set_job(int(helper.id), "polish")
	check(sim._bug_fixing(st, false) > 0.0, "a polisher fixes bugs during development")


func test_office_unlock_and_two_studios() -> void:
	var sim := make_sim()
	check(not sim.has_office(), "no office at start")
	check(sim.office_blocker() != "", "office locked at start")
	check(sim.open_office() != "", "can't open it yet")
	sim.state.cash = 1000000.0
	sim.state.fans = 100000.0
	check(sim.office_blocker() == "", "office unlocks with cash and fans")
	var cash: float = sim.state.cash
	check(sim.open_office() == "", "lease the office")
	check(sim.state.cash < cash, "lease fee paid")
	check(sim.state.studios.size() == 2, "garage stays open beside the office")
	var garage: Dictionary = sim.state.studios[0]
	var office: Dictionary = sim.state.studios[1]
	check(sim.open_office() != "", "only one office")
	check(sim.capacity(int(office.id)) == 2, "office starts with two desks")
	var founder: Dictionary = sim.state.staff[0]
	check(sim.move_staff(int(founder.id), int(office.id)) == "", "founder moves to the office")
	check(sim.staff_in(int(office.id)).size() == 1, "founder works in the office")
	check(sim.start_project("Empty", "space", "action", "coinvault", "small", int(garage.id)) != "", "an empty garage can't make a game")
	check(sim.start_project("Office game", "space", "action", "coinvault", "small", int(office.id)) == "", "office makes a game")
	sim.hire(int(sim.state.candidates[0].id), int(garage.id))
	check(sim.staff_in(int(garage.id)).size() == 1, "hire into the garage")
	check(sim.start_project("Garage game", "fantasy", "action", "coinvault", "small", int(garage.id)) == "", "the garage makes its own game at the same time")
	sim.set_effort([1, 1, 1], int(office.id))
	sim.set_effort([1, 1, 1], int(garage.id))
	var guard := 0
	while (sim.awaiting(int(office.id)) != "release" or sim.awaiting(int(garage.id)) != "release") and guard < 60:
		for st in sim.state.studios:
			if st.awaiting == "effort":
				sim.set_effort([1, 1, 1], int(st.id))
		sim.advance_week()
		guard += 1
	check(guard < 60, "both games finish")
	check(not sim.release(0, int(office.id)).has("error"), "release the office game")
	check(not sim.release(0, int(garage.id)).has("error"), "release the garage game")
	check(sim.state.games.size() == 2, "two games out")
	# The office pays rent each month; the garage doesn't.
	check(float(sim.db.rooms.office.rent_month) > 0.0 and float(sim.db.rooms.garage.rent_month) == 0.0, "only the office has rent")


func test_office_floors() -> void:
	var sim := make_sim()
	check(sim.next_floor() == 0 and sim.floor_blocker() != "", "no floors to rent before the office")
	sim.state.cash = 1000000.0
	sim.state.fans = 100000.0
	sim.open_office()
	var office: Dictionary = sim.state.studios[1]
	check(int(office.floor) == 1 and office.name == "Office", "the office is floor 1")
	check(sim.next_floor() == 2, "floor 2 is next")
	sim.state.cash = 10.0
	check(sim.floor_blocker() != "" and sim.rent_floor() != "", "floor 2 needs money")
	sim.state.cash = 100000000.0
	sim.state.fans = 10000000.0
	var cash: float = sim.state.cash
	check(sim.rent_floor() == "", "rent floor 2")
	check(sim.state.cash < cash, "floor lease fee paid")
	var f2: Dictionary = sim.state.studios[-1]
	check(f2.kind == "office" and int(f2.floor) == 2 and f2.name == "Office floor 2", "floor 2 is an office floor")
	check(sim.capacity(int(f2.id)) == sim.capacity(int(office.id)), "a new floor starts like the first")
	check(sim.placement_error(int(f2.id), "desk", 5.5, 3.5, 0) == "", "floor 2 is the same size as floor 1")
	check(sim.rent_floor() == "" and sim.rent_floor() == "", "rent floors 3 and 4")
	check(sim.next_floor() == 0 and sim.rent_floor() != "", "four floors at most")
	check(sim.office_floors().size() == 4, "four office floors")
	# Every floor pays rent.
	var before: float = sim.state.cash
	sim._month_end()
	var rent := 4.0 * sim.price(float(sim.db.rooms.office.rent_month))
	check(before - float(sim.state.cash) >= rent, "each floor pays rent")
	# Floors survive a save, and older saves get floor numbers.
	var sim2 := make_sim()
	check(sim2.from_save(sim.to_save()) == "", "load a save with floors")
	check(sim2.office_floors().size() == 4 and int(sim2.office_floors()[3].floor) == 4, "floors load back")
	var old: Dictionary = sim.state.duplicate(true)
	old.version = 3
	for st in old.studios:
		st.erase("floor")
	var sim3 := make_sim()
	check(sim3.from_save(JSON.stringify(old)) == "", "load a save from before floors")
	check(int(sim3.state.studios[0].floor) == 0 and int(sim3.state.studios[1].floor) == 1, "old saves get floor numbers")


func test_furniture_placement() -> void:
	var sim := make_sim()
	sim.state.cash = 100000.0
	var gid := int(sim.state.studios[0].id)
	check(sim.placement_error(gid, "plant", 0.0, 0.0, 0) == "", "free floor")
	check(sim.placement_error(gid, "plant", 50.0, 0.0, 0) != "", "outside the room refused")
	check(sim.placement_error(gid, "plant", -1.9, -0.95, 0) != "", "overlap refused")
	check(sim.placement_error(gid, "plant", -3.5, -1.5, 0) != "", "fixed workbench blocks")
	var n: int = sim.studio(gid).layout.size()
	check(sim.buy_furniture(gid, "plant", 0.0, 0.0, 0) == "", "buy a plant")
	check(sim.studio(gid).layout.size() == n + 1, "plant placed")
	var idx := sim.furniture_at(gid, 0.1, 0.1)
	check(idx == n, "find the plant under the cursor")
	check(sim.move_furniture(gid, idx, 0.0, -0.6, 1) == "", "move and turn it")
	check(sim.move_furniture(gid, idx, -1.9, -0.95, 0) != "", "can't move onto a desk")
	var cash: float = sim.state.cash
	check(sim.sell_furniture(gid, idx) == "", "sell it")
	check(float(sim.state.cash) > cash, "sale refunds part of the price")
	check(sim.buy_furniture(gid, "desk", 1.5, -1.2, 0) != "", "garage can't take a fourth desk")
	# Shelves are wider than deep, so turning them changes the footprint
	var a := sim.footprint("shelves", 0.0, 0.0, 0)
	var b := sim.footprint("shelves", 0.0, 0.0, 1)
	check(abs((a[2] - a[0]) - (b[3] - b[1])) < 0.001, "rotation swaps width and depth")


func test_desks_limit_hiring() -> void:
	var sim := make_sim()
	sim.state.cash = 100000.0
	var gid := int(sim.state.studios[0].id)
	var desk := sim.furniture_at(gid, 1.0, 1.15)
	check(desk >= 0, "find a desk")
	check(sim.sell_furniture(gid, desk) == "", "sell a spare desk")
	check(sim.capacity(gid) == 2, "two desks left")
	sim.hire(int(sim.state.candidates[0].id))
	check(sim.hire(int(sim.state.candidates[0].id)) != "", "no desk, no hire")
	check(sim.sell_furniture(gid, sim.furniture_at(gid, -1.9, -0.95)) != "", "can't sell a desk someone uses")


func test_computers_upgrade_by_era() -> void:
	var sim := make_sim()
	check(sim.state.computer == "Terminal on a TV set", "1972 terminal")
	sim.state.cash = 1000000.0
	while sim.year() < 1977 or sim.date().month < 2:
		sim.advance_week()
	check(sim.state.computer == "Home micro", "home micros arrive in 1977")
	check(sim.computer_output() > 1.0, "newer computers add output")


func test_v1_save_migrates() -> void:
	var sim := make_sim()
	var data: Dictionary = JSON.parse_string(sim.to_save())
	data.version = 1
	data.project = {}
	data.awaiting = ""
	data.erase("studios")
	data.erase("active_studio")
	data.erase("computer")
	for s in data.staff:
		s.erase("studio")
		s.erase("job")
	var sim2 := Simulation.new()
	check(sim2.from_save(JSON.stringify(data)) == "", "old save loads")
	check(sim2.state.studios.size() == 1, "one garage")
	check(int(sim2.state.staff[0].studio) == int(sim2.state.studios[0].id), "staff placed in the garage")
	check(sim2.state.staff[0].job == "both", "staff on Design & Tech")


## An office with the founder and a hire, and money to build.
func office_sim() -> Simulation:
	var sim := make_sim()
	sim.state.cash = 1000000.0
	sim.state.fans = 100000.0
	sim.open_office()
	var oid := int(sim.state.studios[1].id)
	sim.set_active_studio(oid)
	sim.move_staff(int(sim.state.staff[0].id), oid)
	sim.hire(int(sim.state.candidates[0].id), oid)
	return sim


func test_rooms_set_jobs() -> void:
	var sim := office_sim()
	var oid := int(sim.state.active_studio)
	check(sim.create_room(int(sim.state.studios[0].id), "design", [-3, -2, 0, 1]) != "", "no rooms in the garage")
	check(sim.create_room(oid, "design", [-6.9, -4.9, -2.4, 1.6]) == "", "mark a design room around the two desks")
	check(sim.create_room(oid, "programming", [-3.0, -4.9, 1.0, 0.0]) != "", "rooms can't overlap")
	check(sim.create_room(oid, "qa", [2.0, 2.0, 3.0, 3.0]) != "", "too small")
	check(sim.create_room(oid, "programming", [-2.0, -4.9, 3.0, 1.6]) == "", "mark a programming room")
	var founder: Dictionary = sim.state.staff[0]
	check(sim.job_of(founder) == "design", "a desk in the design room makes a designer")
	check(sim.set_job(int(founder.id), "tech") != "", "the room sets the job, not the menu")
	check(sim.buy_furniture(oid, "desk", 0.5, -2.6, 0) == "", "buy a desk in the programming room")
	var prog: Dictionary = sim.state.studios[1].rooms[1]
	check(sim.free_desks_in(oid, int(prog.id)) == 1, "one free desk in programming")
	check(sim.seat_in_room(int(founder.id), int(prog.id)) == "", "seat the founder in programming")
	check(sim.job_of(founder) == "tech", "now a programmer")
	check(sim.seat_in_room(int(founder.id), -1) != "", "no free desk on the open floor")
	check(sim.delete_room(oid, int(prog.id)) == "", "delete the room")
	check(sim.job_of(founder) == str(founder.job), "back to their own job on the open floor")


func test_walls_and_doors() -> void:
	var sim := office_sim()
	var oid := int(sim.state.active_studio)
	sim.create_room(oid, "design", [-6.9, -4.9, -2.4, 1.6])
	var room: Dictionary = sim.state.studios[1].rooms[0]
	var cash: float = sim.state.cash
	check(sim.build_walls(oid, int(room.id)) == "", "build walls")
	check(sim.state.cash < cash, "walls cost money")
	check(sim.placement_error(oid, "shelves", -2.4, -1.0, 0) != "", "nothing can straddle a wall")
	var door := sim.door_rect(room)
	check(sim.placement_error(oid, "plant", (door[0] + door[2]) / 2.0, door[1] + 0.25, 0) != "", "the door stays clear")
	check(sim.placement_error(oid, "plant", -6.0, 1.0, 0) == "", "inside the room is fine")
	check(sim.remove_walls(oid, int(room.id)) == "", "walls come down")


func test_wall_items_need_a_wall() -> void:
	var sim := office_sim()
	var oid := int(sim.state.active_studio)
	check(sim.placement_error(oid, "poster", 2.0, 0.0, 0) != "", "a poster can't float mid-room")
	var snap := sim.wall_snap(oid, "poster", 2.0, -4.5)
	check(snap.size() == 3 and int(snap[2]) == 0, "snaps to the back wall")
	check(sim.buy_furniture(oid, "poster", snap[0], snap[1], snap[2]) == "", "hang a poster on the back wall")
	var left := sim.wall_snap(oid, "awards", -6.5, 3.0)
	check(left.size() == 3 and int(left[2]) == 3, "awards wall snaps to the left wall")
	sim.create_room(oid, "research", [1.0, -1.0, 5.0, 3.0])
	var room: Dictionary = sim.state.studios[1].rooms[0]
	check(sim.wall_snap(oid, "poster", 3.0, -0.8).is_empty(), "no wall to hang on before walls are built")
	sim.build_walls(oid, int(room.id))
	var inside := sim.wall_snap(oid, "poster", 3.0, -0.8)
	check(inside.size() == 3, "a walled room's wall takes posters")
	check(sim.buy_furniture(oid, "poster", inside[0], inside[1], inside[2]) == "", "hang it in the room")
	check(sim.remove_walls(oid, int(room.id)) != "", "can't take down walls with posters on them")


func test_awards() -> void:
	var sim := make_sim()
	var game := {"title": "Star Lancer"}
	sim._award("Critics' Choice", game)
	sim._award("Critics' Choice", game)
	check(sim.state.awards.size() == 1, "an award is won once")
	check(sim.state.awards[0].game == "Star Lancer", "award names the game")
