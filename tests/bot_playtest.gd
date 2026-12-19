extends SceneTree
## Bots play the game headless to check the balance.
## Run: godot --headless --path . --script res://tests/bot_playtest.gd
## The "random" bot picks at random; the "smart" bot plays like someone who
## has learned the game. A good balance has random play struggling and smart
## play growing steadily.

const Simulation = preload("res://src/sim/simulation.gd")

const RUNS := 20
const END_YEAR := 1986


func _init() -> void:
	for strategy in ["random", "smart"]:
		var bankrupt := 0
		var cash_total := 0.0
		var scores := []
		var bankrupt_years := []
		var lines := []
		for run in RUNS:
			var r := play(strategy, 1000 + run)
			if r.bankrupt:
				bankrupt += 1
				bankrupt_years.append(r.year)
			cash_total += r.cash
			scores.append(r.avg_score)
			if run < 3:
				lines.append("   seed %d: %s" % [1000 + run, r.summary])
		scores.sort()
		print("\n== %s bot, %d runs to %d ==" % [strategy, RUNS, END_YEAR])
		for l in lines:
			print(l)
		print("   bankrupt: %d/%d %s" % [bankrupt, RUNS, str(bankrupt_years)])
		print("   median average score: %.1f" % scores[scores.size() / 2])
		print("   mean final cash: $%s" % Simulation._money(cash_total / RUNS))
	quit()


func play(strategy: String, seed_value: int) -> Dictionary:
	var sim := Simulation.new()
	sim.new_game("Bot", seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7
	var score_sum := 0.0
	var made := 0
	while not sim.state.game_over and sim.year() < END_YEAR:
		if sim.project().is_empty():
			if strategy == "smart":
				smart_manage(sim)
				smart_start(sim)
			else:
				random_start(sim, rng)
		elif sim.awaiting() == "effort":
			if strategy == "smart":
				sim.set_effort(smart_effort(sim))
			else:
				sim.set_effort([1, 1, 1])
		elif sim.awaiting() == "release":
			if strategy == "smart" and sim.project().stage == "done" and not sim.project().has("polished"):
				var p: Dictionary = sim.project()
				var density: float = float(p.bugs) / max(float(p.design) + float(p.tech), 1.0)
				if density > 0.03:
					sim.project().polished = true
					sim.polish(2)
					sim.advance_week()
					continue
			var mk := 0
			if strategy == "smart":
				var options := sim.available_marketing()
				for i in options:
					if sim.price(float(sim.db.balance.marketing[i].cost)) * 4.0 < float(sim.state.cash):
						mk = i
			var res := sim.release(mk)
			if res.has("game"):
				score_sum += float(res.game.score)
				made += 1
		sim.advance_week()
	var summary := "%s, $%s, %d games, avg score %.1f, staff %d, research %d" % [
		"bankrupt %d" % sim.year() if sim.state.game_over else "reached %d" % sim.year(),
		Simulation._money(sim.state.cash), made, score_sum / max(made, 1),
		sim.state.staff.size(), sim.state.researched.size()]
	summary += ", office %s" % (str(sim.state.get("office_year", "-")))
	return {
		"bankrupt": sim.state.game_over, "year": sim.year(), "cash": float(sim.state.cash),
		"avg_score": score_sum / max(made, 1), "summary": summary,
	}


func random_start(sim: Simulation, rng: RandomNumberGenerator) -> void:
	var t: Array = sim.available_topics()
	var g: Array = sim.available_genres()
	var p: Array = sim.available_platforms()
	var s: Array = sim.available_sizes()
	sim.start_project("", t[rng.randi() % t.size()], g[rng.randi() % g.size()], p[rng.randi() % p.size()], s[rng.randi() % s.size()])
	for r in sim.db.research:
		sim.buy_research(r.id)


func smart_manage(sim: Simulation) -> void:
	for r in ["topics_1", "marketing", "bug_tracker", "size_medium", "genre_rpg", "topics_2", "dev_tools"]:
		sim.buy_research(r)
	# Hire when the bank can cover a year of their salary.
	if sim.free_seats() > 0 and sim.state.games.size() >= 2:
		var best: Dictionary = {}
		for c in sim.state.candidates:
			if best.is_empty() or float(c.design) + float(c.tech) > float(best.design) + float(best.tech):
				best = c
		if not best.is_empty() and float(sim.state.cash) > sim.price(float(best.salary)) * 12.0 + 5000.0:
			sim.hire(int(best.id))
	# Move to an office once the bank can carry the rent, then fill it.
	if not sim.has_office() and sim.office_blocker() == "" and float(sim.state.cash) > sim.office_lease_fee() * 4.0:
		sim.open_office()
		sim.state.office_year = sim.year()
		var office := int(sim.state.studios[-1].id)
		for s in sim.state.staff.duplicate():
			sim.move_staff(int(s.id), office)
		sim.set_active_studio(office)
	if sim.has_office() and sim.capacity() < int(sim.db.rooms.office.max_desks) and float(sim.state.cash) > sim.furniture_price("desk") * 10.0:
		for spot in [Vector2(-0.4, -1.6), Vector2(-0.4, 0.6), Vector2(1.8, -1.6), Vector2(1.8, 0.6)]:
			if sim.buy_furniture(-1, "desk", spot.x, spot.y, 0) == "":
				break
	# Put each person on what they're best at; the founder covers both.
	for s in sim.state.staff:
		if s.founder:
			continue
		var gap: float = float(s.design) - float(s.tech)
		sim.set_job(int(s.id), "both" if abs(gap) < 4.0 else ("design" if gap > 0.0 else "tech"))


func smart_start(sim: Simulation) -> void:
	var best_score := -1e9
	var pick := []
	for p in sim.available_platforms():
		var aud := sim.platform_audience(p)
		for g in sim.available_genres():
			var fit: float = float(sim.db.platform(p).fit.get(g, 1.0))
			for t in sim.available_topics():
				var combo := "%s/%s" % [t, g]
				if combo == sim.state.last_combo:
					continue
				var m: int = int(sim.state.match[t][g])
				var v: float = m * 2.0 + fit * 3.0 + log(max(aud, 1.0)) * 0.6
				if v > best_score:
					best_score = v
					pick = [t, g, p]
	var size := "medium" if sim.available_sizes().has("medium") and sim.state.staff.size() >= 2 else "small"
	sim.start_project("", pick[0], pick[1], pick[2], size)


func smart_effort(sim: Simulation) -> Array:
	var g := sim.db.genre(sim.project().genre)
	var out := []
	for a in sim.phase_areas(int(sim.project().phase)):
		out.append(pow(float(g.areas[a.id]), 3.0))
	return out
