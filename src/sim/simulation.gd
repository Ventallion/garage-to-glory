extends RefCounted
## The whole game simulation, with no UI. Screens, bots and tests all drive
## the game through this class, so the rules can run thousands of weeks fast.
##
## All game data lives in `state`, a plain Dictionary that saves straight to JSON.
## Money in `state` is in current (nominal) dollars. Prices in the data files
## are in 1972 dollars and are scaled with the CPI table when charged.

signal logged(text: String)

const ContentDB = preload("res://src/sim/content_db.gd")
const SAVE_VERSION := 1
const WEEK := 7 * 86400

var db: ContentDB
var state: Dictionary = {}
var rng := RandomNumberGenerator.new()


func _init(content: ContentDB = null) -> void:
	if content == null:
		content = ContentDB.new()
		content.load_dir("res://data")
	db = content


# ---------------------------------------------------------------- new game

func new_game(studio_name: String, seed_value: int = -1) -> void:
	if seed_value < 0:
		seed_value = randi()
	rng.seed = seed_value
	var b := db.balance
	var start := Time.get_unix_time_from_datetime_dict({"year": int(b.start_year), "month": 1, "day": 3})
	state = {
		"version": SAVE_VERSION,
		"seed": seed_value,
		"studio_name": studio_name.strip_edges() if studio_name.strip_edges() != "" else "Garage Studio",
		"unix": int(start),
		"weeks": 0,
		"cash": float(b.start_cash),
		"fans": 0.0,
		"rp": 0.0,
		"red_months": 0,
		"game_over": false,
		"game_over_reason": "",
		"milestone_hit": false,
		"staff": [],
		"candidates": [],
		"next_id": 1,
		"researched": [],
		"match": _reshuffled_matches(),
		"known": {},
		"project": {},
		"awaiting": "",
		"games": [],
		"ips": [],
		"best_quality": 0.0,
		"last_combo": "",
		"log": [],
	}
	var founder := {
		"id": _next_id(), "name": "You", "founder": true,
		"design": 32.0, "tech": 32.0, "salary": 0.0,
	}
	state.staff.append(founder)
	_refresh_candidates()
	_log("%s opens in a garage." % state.studio_name)


func _next_id() -> int:
	var id: int = int(state.next_id)
	state.next_id = id + 1
	return id


## Each run nudges about a quarter of the topic and genre matches up or down,
## so the best combos are never the same twice.
func _reshuffled_matches() -> Dictionary:
	var out := {}
	var share: float = db.balance.match_reshuffle_share
	for t in db.topics:
		var row := {}
		for g in t.match:
			var v: int = int(t.match[g])
			if rng.randf() < share:
				v = clamp(v + (1 if rng.randf() < 0.5 else -1), 1, 3)
			row[g] = v
		out[t.id] = row
	return out


# ---------------------------------------------------------------- time

func date() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(int(state.unix))


func year() -> int:
	return int(date().year)


## The year as a decimal, such as 1977.5 for early July 1977.
func year_frac() -> float:
	var d := date()
	var jan1 := Time.get_unix_time_from_datetime_dict({"year": d.year, "month": 1, "day": 1})
	return float(d.year) + float(int(state.unix) - jan1) / (365.25 * 86400.0)


func date_text() -> String:
	var d := date()
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %d" % [d.day, months[d.month - 1], d.year]


func price(amount_1972: float) -> float:
	return amount_1972 * db.inflation(year())


## Moves the game on by one week. Returns the texts logged this week.
func advance_week() -> Array:
	var logged_before: int = state.log.size()
	if state.game_over:
		return []
	var month_before: int = date().month
	var platforms_before := available_platforms()
	state.unix = int(state.unix) + WEEK
	state.weeks = int(state.weeks) + 1

	_sales_tick()
	if not state.project.is_empty() and state.awaiting == "":
		_dev_tick()

	for p in available_platforms():
		if not platforms_before.has(p):
			_log("%s launches %s." % [db.platform(p).maker, db.platform(p).name])

	if date().month != month_before:
		_month_end()

	if not state.milestone_hit and state.cash >= float(db.balance.milestone_cash):
		state.milestone_hit = true
		_log("Milestone: %s has $%s in the bank." % [state.studio_name, _money(state.cash)])

	var out := []
	for i in range(logged_before, state.log.size()):
		out.append(state.log[i].text)
	return out


func _month_end() -> void:
	var cost := price(float(db.balance.living_cost_month))
	for s in state.staff:
		cost += price(float(s.salary))
	state.cash -= cost
	if state.cash < 0.0:
		state.red_months = int(state.red_months) + 1
		var left: int = int(db.balance.bankrupt_months) - int(state.red_months)
		if left <= 0:
			state.game_over = true
			state.game_over_reason = "The bank closed %s after %d months in the red." % [state.studio_name, int(state.red_months)]
			_log(state.game_over_reason)
		else:
			_log("In the red! %d more month%s like this and the studio closes." % [left, "" if left == 1 else "s"])
	else:
		state.red_months = 0
	_refresh_candidates()


# ---------------------------------------------------------------- staff

func garage_capacity() -> int:
	return int(db.balance.garage_capacity)


func _refresh_candidates() -> void:
	state.candidates = []
	var names: Dictionary = db.balance.names
	var era_bonus: float = (year() - 1972) * 0.8
	for i in int(db.balance.candidates_per_refresh):
		var design: float = round(rng.randf_range(12, 40) + era_bonus)
		var tech: float = round(rng.randf_range(12, 40) + era_bonus)
		state.candidates.append({
			"id": _next_id(),
			"name": "%s %s" % [names.first[rng.randi() % names.first.size()], names.last[rng.randi() % names.last.size()]],
			"founder": false,
			"design": design,
			"tech": tech,
			"salary": round(float(db.balance.salary_per_skill_month) * (design + tech) / 2.0),
		})


func hire_fee() -> float:
	return price(float(db.balance.hire_fee))


## Returns "" on success, or the reason it failed.
func hire(candidate_id: int) -> String:
	if state.staff.size() >= garage_capacity():
		return "The garage is full (%d people)." % garage_capacity()
	var fee := hire_fee()
	if state.cash < fee:
		return "Not enough money for the hiring fee."
	for i in state.candidates.size():
		var c: Dictionary = state.candidates[i]
		if int(c.id) == candidate_id:
			state.candidates.remove_at(i)
			state.staff.append(c)
			state.cash -= fee
			_log("%s joins the studio for $%s a month." % [c.name, _money(price(c.salary))])
			return ""
	return "That candidate is gone."


func fire(staff_id: int) -> String:
	for i in state.staff.size():
		var s: Dictionary = state.staff[i]
		if int(s.id) == staff_id:
			if s.founder:
				return "You can't fire yourself."
			state.staff.remove_at(i)
			_log("%s leaves the studio." % s.name)
			return ""
	return "No such person."


# ---------------------------------------------------------------- research

func has_research(id: String) -> bool:
	return state.researched.has(id)


func buy_research(id: String) -> String:
	var item := db.research_item(id)
	if item.is_empty():
		return "Unknown research."
	if has_research(id):
		return "Already researched."
	if state.rp < float(item.cost):
		return "Not enough research points."
	state.rp -= float(item.cost)
	state.researched.append(id)
	_log("Research done: %s." % item.name)
	return ""


func _research_mult(effect_type: String) -> float:
	var m := 1.0
	for id in state.researched:
		var e: Dictionary = db.research_item(id).get("effect", {})
		if e.get("type", "") == effect_type:
			m *= float(e.value)
	return m


# ---------------------------------------------------------------- choices on offer

func available_topics() -> Array:
	var out := []
	for t in db.topics:
		if not t.has("requires_research") or has_research(t.requires_research):
			out.append(t.id)
	return out


func available_genres() -> Array:
	var out := []
	for g in db.genres:
		if year() < int(g.available_from):
			continue
		if g.has("requires_research") and not has_research(g.requires_research):
			continue
		out.append(g.id)
	return out


func available_platforms() -> Array:
	var out := []
	var t := year_frac()
	for p in db.platforms:
		if t >= float(p.launch) and t < float(p.retire):
			out.append(p.id)
	return out


func available_sizes() -> Array:
	var out := []
	for id in db.balance.sizes:
		var s: Dictionary = db.balance.sizes[id]
		if not s.has("requires_research") or has_research(s.requires_research):
			out.append(id)
	return out


func available_marketing() -> Array:
	var out := []
	var list: Array = db.balance.marketing
	for i in list.size():
		var m: Dictionary = list[i]
		if not m.has("requires_research") or has_research(m.requires_research):
			out.append(i)
	return out


## Players who can buy a game on this platform now, in units.
func platform_audience(platform_id: String, at_year: float = -1.0) -> float:
	var p := db.platform(platform_id)
	if p.is_empty():
		return 0.0
	var t := year_frac() if at_year < 0.0 else at_year
	var launch: float = p.launch
	var peak: float = p.peak
	var retire: float = p.retire
	var a: float
	if t < launch or t >= retire:
		return 0.0
	elif t < peak:
		a = lerp(float(p.audience_start), float(p.audience_peak), (t - launch) / max(peak - launch, 0.01))
	else:
		a = lerp(float(p.audience_peak), float(p.audience_peak) * 0.1, (t - peak) / max(retire - peak, 0.01))
	return a * 1000.0


# ---------------------------------------------------------------- making a game

func start_project(title: String, topic_id: String, genre_id: String, platform_id: String, size_id: String) -> String:
	if not state.project.is_empty():
		return "You are already making a game."
	if not available_topics().has(topic_id):
		return "That topic is not available."
	if not available_genres().has(genre_id):
		return "That genre is not available."
	if not available_platforms().has(platform_id):
		return "That platform is not on sale."
	if not available_sizes().has(size_id):
		return "That size is not available."
	var fee := price(float(db.platform(platform_id).license_fee))
	if fee > 0.0 and state.cash < fee:
		return "You can't afford the $%s license fee." % _money(fee)
	state.cash -= fee
	if title.strip_edges() == "":
		title = "%s %s" % [db.topic(topic_id).name, db.genre(genre_id).name]
	var points := {}
	for a in db.balance.areas:
		points[a.id] = 0.0
	state.project = {
		"title": title.strip_edges(),
		"topic": topic_id, "genre": genre_id, "platform": platform_id, "size": size_id,
		"stage": "dev", "phase": 0, "week_in_phase": 0,
		"effort": [[], [], []],
		"points": points,
		"design": 0.0, "tech": 0.0, "bugs": 0.0,
		"weeks": 0, "polish_left": 0,
		"started": date_text(),
	}
	state.awaiting = "effort"
	_log("Work begins on %s." % state.project.title)
	return ""


## The three areas worked on in a development phase (0, 1 or 2).
func phase_areas(phase: int) -> Array:
	var out := []
	for a in db.balance.areas:
		if int(a.phase) == phase:
			out.append(a)
	return out


## Sets how effort is split across the current phase's three areas, then
## lets development continue. Values are normalised, so [1, 1, 2] is fine.
func set_effort(shares: Array) -> String:
	if state.awaiting != "effort":
		return "No phase is waiting to start."
	var total := 0.0
	for v in shares:
		total += max(float(v), 0.0)
	if shares.size() != 3 or total <= 0.0:
		return "Give three effort values, not all zero."
	var norm := []
	for v in shares:
		norm.append(max(float(v), 0.0) / total)
	state.project.effort[int(state.project.phase)] = norm
	state.awaiting = ""
	return ""


func _team_output() -> Dictionary:
	var base: float = db.balance.base_output_week
	var d := 0.0
	var t := 0.0
	for s in state.staff:
		d += float(s.design) / 30.0 * base
		t += float(s.tech) / 30.0 * base
	return {"design": d, "tech": t * _research_mult("tech_mult")}


func _avg_tech() -> float:
	var t := 0.0
	for s in state.staff:
		t += float(s.tech)
	return t / max(state.staff.size(), 1)


func _dev_tick() -> void:
	var p: Dictionary = state.project
	state.cash -= price(float(db.balance.dev_cost_week)) * state.staff.size()
	p.weeks = int(p.weeks) + 1
	if p.stage == "polish":
		var removed: float = float(db.balance.polish_bugs_week) * _avg_tech() / 30.0 * state.staff.size()
		p.bugs = max(0.0, float(p.bugs) - removed)
		p.polish_left = int(p.polish_left) - 1
		if int(p.polish_left) <= 0:
			p.stage = "done"
			state.awaiting = "release"
		return

	var out := _team_output()
	var noise := rng.randf_range(0.85, 1.15)
	var phase: int = int(p.phase)
	var areas := phase_areas(phase)
	var effort: Array = p.effort[phase]
	var tech_this_week := 0.0
	for i in areas.size():
		var a: Dictionary = areas[i]
		var share: float = effort[i]
		var w: float = a.design_weight
		var d_pts: float = share * w * out.design * noise
		var t_pts: float = share * (1.0 - w) * out.tech * noise
		p.points[a.id] = float(p.points[a.id]) + d_pts + t_pts
		p.design = float(p.design) + d_pts
		p.tech = float(p.tech) + t_pts
		tech_this_week += t_pts
	p.bugs = float(p.bugs) + tech_this_week * 0.08 * (30.0 / max(_avg_tech(), 5.0)) * _research_mult("bug_mult")

	p.week_in_phase = int(p.week_in_phase) + 1
	var per_phase: int = int(db.balance.sizes[p.size].weeks_per_phase)
	if int(p.week_in_phase) >= per_phase:
		p.week_in_phase = 0
		p.phase = phase + 1
		if int(p.phase) >= 3:
			p.stage = "done"
			state.awaiting = "release"
			_log("%s is finished. Polish it or release it." % p.title)
		else:
			state.awaiting = "effort"


func project_progress() -> float:
	var p: Dictionary = state.project
	if p.is_empty():
		return 0.0
	var per_phase: int = int(db.balance.sizes[p.size].weeks_per_phase)
	if p.stage != "dev":
		return 1.0
	return (float(p.phase) * per_phase + float(p.week_in_phase)) / (3.0 * per_phase)


func polish(weeks: int) -> String:
	if state.awaiting != "release":
		return "The game isn't finished yet."
	state.project.stage = "polish"
	state.project.polish_left = max(weeks, 1)
	state.awaiting = ""
	return ""


# ---------------------------------------------------------------- reviews

## Scores the current project. Returns quality (1 to 10) and a breakdown
## of every reason, so the player can always see why a score happened.
func evaluate(p: Dictionary) -> Dictionary:
	var b := db.balance
	var g := db.genre(p.genre)
	var plat := db.platform(p.platform)
	var breakdown := []
	var q: float = float(b.score_start)
	breakdown.append(["Starting point", q])

	var total: float = float(p.design) + float(p.tech)
	var expected: float = float(b.sizes[p.size].expected_points) * exp(float(b.era_expect_growth) * (year_frac() - float(b.start_year)))
	var ratio: float = total / max(expected, 1.0)
	var content: float = clamp((ratio - 1.0) * 4.0, -3.0, 1.5)
	breakdown.append(["Content against what %d players expect" % year(), content])

	var m: int = int(state.match[p.topic][p.genre])
	var match_val: float = [0.0, -1.5, 0.0, 1.5][m]
	breakdown.append(["%s and %s together" % [db.topic(p.topic).name, g.name], match_val])

	var fit: float = float(plat.fit.get(p.genre, 1.0))
	var fit_val: float = clamp((fit - 1.0) * 3.0, -1.8, 1.0)
	breakdown.append(["%s suits %s games" % [plat.name, g.name] if fit_val >= 0.0 else "%s is a poor fit for %s" % [plat.name, g.name], fit_val])

	var focus := 0.0
	var uniform := 0.0
	for phase in 3:
		var areas := phase_areas(phase)
		var effort: Array = p.effort[phase]
		for i in areas.size():
			var imp: float = float(g.areas[areas[i].id])
			focus += float(effort[i]) * imp
			uniform += imp / 3.0
	var focus_val: float = clamp((focus / max(uniform, 0.01) - 1.0) * 5.0, -1.5, 1.5)
	breakdown.append(["Focus on what %s games need" % g.name, focus_val])

	var dr: float = float(p.design) / max(total, 1.0)
	var diff: float = abs(dr - float(g.design_ratio))
	var bal_val: float = 0.5 if diff < 0.08 else -clamp((diff - 0.08) * 6.0, 0.0, 1.5)
	breakdown.append(["Balance of design and tech", bal_val])

	var bug_val: float = -clamp(float(p.bugs) / max(total, 1.0) * 12.0, 0.0, 3.0)
	breakdown.append(["Bugs (%d left)" % int(round(float(p.bugs))), bug_val])

	var parts := 0.0
	for item in breakdown:
		parts += float(item[1])

	var combo: String = "%s/%s" % [p.topic, p.genre]
	if combo == state.last_combo:
		breakdown.append(["Same topic and genre as your last game", -1.0])
		parts -= 1.0
	if state.games.size() > 0:
		var best: float = state.best_quality
		if parts > best + 0.3:
			breakdown.append(["Better than your best so far", 0.4])
			parts += 0.4
		elif parts < best - 2.0:
			breakdown.append(["Fans expected more from you", -0.5])
			parts -= 0.5

	q = clamp(parts, 1.0, 10.0)
	return {"quality": q, "breakdown": breakdown, "content_ratio": ratio}


func release(marketing_index: int = 0) -> Dictionary:
	if state.awaiting != "release":
		return {"error": "The game isn't ready to release."}
	if not available_marketing().has(marketing_index):
		return {"error": "That marketing option isn't available."}
	var mk: Dictionary = db.balance.marketing[marketing_index]
	var mk_cost := price(float(mk.cost))
	if state.cash < mk_cost:
		return {"error": "Not enough money for that marketing."}
	state.cash -= mk_cost

	var p: Dictionary = state.project
	var ev := evaluate(p)
	var quality: float = ev.quality

	var reviews := []
	var sum := 0.0
	for o in db.outlets:
		var s: float = quality + float(o.harsh) + float(o.bias.get(p.genre, 0.0)) + rng.randf_range(-0.6, 0.6)
		var score: int = int(clamp(round(s), 1, 10))
		reviews.append({"outlet": o.name, "score": score})
		sum += score
	var avg: float = sum / max(db.outlets.size(), 1)

	# Sales
	var b := db.balance
	var audience := platform_audience(p.platform)
	var fan_boost: float = 1.0 + 0.5 * float(state.fans) / (float(state.fans) + 100000.0)
	var total_units: float = audience * float(b.base_share) * pow(avg / 10.0, 4.0) \
		* float(b.sizes[p.size].sales_mult) * fan_boost * float(mk.mult) * rng.randf_range(0.85, 1.15)
	var weeks: int = int(b.sales_weeks)
	var curve := []
	var curve_sum := 0.0
	for k in weeks:
		var w: float = exp(-float(k) / 6.0) * (0.6 if k == 0 else 1.0)
		curve.append(w)
		curve_sum += w
	var weekly := []
	for w in curve:
		weekly.append(total_units * w / curve_sum)

	var game := {
		"id": _next_id(),
		"title": p.title, "topic": p.topic, "genre": p.genre, "platform": p.platform, "size": p.size,
		"released": date_text(), "year": year(),
		"quality": quality, "score": avg, "reviews": reviews, "breakdown": ev.breakdown,
		"weekly": weekly, "week": 0,
		"units": 0.0, "revenue": 0.0,
		"unit_revenue": price(float(db.platform(p.platform).unit_revenue)),
		"marketing": mk.name,
	}

	# Every game is an IP from day one, so franchises and media plug in later.
	var ip := {
		"id": _next_id(), "name": p.title, "games": [game.id],
		"reach": 0.0, "love": avg * 10.0,
		"world_depth": (float(p.points.story) + float(p.points.dialogue) + float(p.points.world)) / 10.0,
		"fatigue": 0.0, "audience": "general",
	}
	game.ip = ip.id
	state.ips.append(ip)
	state.games.append(game)

	# What the studio learns
	var combo: String = "%s/%s" % [p.topic, p.genre]
	state.known[combo] = int(state.match[p.topic][p.genre])
	state.last_combo = combo
	state.best_quality = max(float(state.best_quality), quality)
	var rp_gain: float = 4.0 + avg * 1.2 + (float(p.design) + float(p.tech)) / 40.0
	state.rp = float(state.rp) + rp_gain
	for s in state.staff:
		var grow: float = float(b.skill_growth)
		s.design = float(s.design) + grow * (1.0 - float(s.design) / 100.0) * rng.randf_range(0.7, 1.3)
		s.tech = float(s.tech) + grow * (1.0 - float(s.tech) / 100.0) * rng.randf_range(0.7, 1.3)

	state.project = {}
	state.awaiting = ""
	_log("%s is out. Average review score %.1f." % [game.title, avg])
	return {"game": game, "rp_gain": rp_gain}


func _sales_tick() -> void:
	for g in state.games:
		var k: int = int(g.week)
		if k >= g.weekly.size():
			continue
		var units: float = g.weekly[k]
		var rev: float = units * float(g.unit_revenue)
		g.units = float(g.units) + units
		g.revenue = float(g.revenue) + rev
		g.week = k + 1
		state.cash = float(state.cash) + rev
		state.fans = max(0.0, float(state.fans) + units * clamp((float(g.score) - 5.0) / 50.0, -0.05, 0.1))
		for ip in state.ips:
			if int(ip.id) == int(g.ip):
				ip.reach = float(ip.reach) + units / 1000.0
		if g.week == g.weekly.size():
			_log("%s leaves the shops: %s copies, $%s." % [g.title, _money(g.units), _money(g.revenue)])


# ---------------------------------------------------------------- save and load

func to_save() -> String:
	var copy := state.duplicate(true)
	copy.rng_state = str(rng.state)
	return JSON.stringify(copy, "\t", true, true)


func from_save(text: String) -> String:
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return "That save file can't be read."
	var data: Dictionary = json.data
	if int(data.get("version", 0)) != SAVE_VERSION:
		return "That save comes from a different version of the game."
	rng.seed = int(data.seed)
	if data.has("rng_state"):
		rng.state = int(str(data.rng_state))
		data.erase("rng_state")
	state = data
	return ""


func save_to(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Couldn't write the save file."
	f.store_string(to_save())
	return ""


func load_from(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "No save found."
	return from_save(FileAccess.get_file_as_string(path))


# ---------------------------------------------------------------- helpers

func _log(text: String) -> void:
	state.log.append({"date": date_text(), "text": text})
	if state.log.size() > 200:
		state.log.remove_at(0)
	logged.emit(text)


static func _money(v: float) -> String:
	var neg := v < 0.0
	var s := str(int(round(abs(v))))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if neg else "") + s + out


func money(v: float) -> String:
	return _money(v)
