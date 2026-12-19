extends RefCounted
## The whole game simulation, with no UI. Screens, bots and tests all drive
## the game through this class, so the rules can run thousands of weeks fast.
##
## All game data lives in `state`, a plain Dictionary that saves straight to JSON.
## Money in `state` is in current (nominal) dollars. Prices in the data files
## are in 1972 dollars and are scaled with the CPI table when charged.

signal logged(text: String)

const ContentDB = preload("res://src/sim/content_db.gd")
const SAVE_VERSION := 4
## What a person can work on. "both" splits their time between design and tech.
const JOBS := ["both", "design", "tech", "polish", "research"]
const JOB_NAMES := {"both": "Design & Tech", "design": "Design", "tech": "Tech", "polish": "Polish", "research": "Research"}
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
		"studios": [],
		"active_studio": 0,
		"computer": db.computer_for(int(b.start_year)).name,
		"games": [],
		"awards": [],
		"ips": [],
		"best_quality": 0.0,
		"last_combo": "",
		"log": [],
	}
	var garage := _new_studio("garage")
	state.studios.append(garage)
	state.active_studio = garage.id
	var founder := {
		"id": _next_id(), "name": "You", "founder": true,
		"design": 32.0, "tech": 32.0, "salary": 0.0,
		"studio": garage.id, "job": "both", "desk": -1,
	}
	state.staff.append(founder)
	_seat_all(int(garage.id))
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
	for st in state.studios:
		if not st.project.is_empty() and st.awaiting == "":
			_dev_tick(st)
	_research_tick()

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
	_check_computers()
	var cost := price(float(db.balance.living_cost_month))
	for s in state.staff:
		cost += price(float(s.salary))
	for st in state.studios:
		cost += price(float(db.rooms[st.kind].rent_month))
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

## Seats in a studio: one per desk, up to what the room allows.
func capacity(studio_id: int = -1) -> int:
	var st := studio(studio_id)
	if st.is_empty():
		return 0
	return desks(int(st.id)).size()


## Kept for slice 0.1 callers: the seats in the garage.
func garage_capacity() -> int:
	return capacity(int(state.studios[0].id))


func staff_in(studio_id: int = -1) -> Array:
	var sid := _sid(studio_id)
	var out := []
	for s in state.staff:
		if int(s.studio) == sid:
			out.append(s)
	return out


func free_seats(studio_id: int = -1) -> int:
	return capacity(studio_id) - staff_in(studio_id).size()


## The job a new hire starts on: whichever of design or tech they are better at.
func _default_job(p: Dictionary) -> String:
	if abs(float(p.design) - float(p.tech)) < 4.0:
		return "both"
	return "design" if float(p.design) > float(p.tech) else "tech"


func set_job(staff_id: int, job: String) -> String:
	if not JOBS.has(job):
		return "Unknown job."
	for s in state.staff:
		if int(s.id) == staff_id:
			var room := room_of(s)
			if not room.is_empty():
				return "%s works in the %s room, which sets their job. Seat them on the open floor to choose it by hand." % [s.name, db.room_type(room.type).name]
			s.job = job
			return ""
	return "No such person."


## Moves someone to another studio, if it has a free desk.
func move_staff(staff_id: int, studio_id: int) -> String:
	var st := studio(studio_id)
	if st.is_empty():
		return "No such studio."
	for s in state.staff:
		if int(s.id) == staff_id:
			if int(s.studio) == int(st.id):
				return "%s already works there." % s.name
			if free_seats(int(st.id)) <= 0:
				return "No free desk in the %s." % st.name
			s.studio = int(st.id)
			s.desk = -1
			_seat_all(int(st.id))
			_log("%s to the %s." % ["You move" if s.founder else "%s moves" % s.name, st.name.to_lower()])
			return ""
	return "No such person."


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


## Returns "" on success, or the reason it failed. New people join the
## given studio, or the one on screen.
func hire(candidate_id: int, studio_id: int = -1) -> String:
	var st := studio(studio_id)
	if free_seats(int(st.id)) <= 0:
		return "The %s is full (%d desk%s). Buy a desk or move somewhere bigger." % [
			st.name.to_lower(), capacity(int(st.id)), "" if capacity(int(st.id)) == 1 else "s"]
	var fee := hire_fee()
	if state.cash < fee:
		return "Not enough money for the hiring fee."
	for i in state.candidates.size():
		var c: Dictionary = state.candidates[i]
		if int(c.id) == candidate_id:
			state.candidates.remove_at(i)
			c.studio = int(st.id)
			c.job = _default_job(c)
			c.desk = -1
			state.staff.append(c)
			_seat_all(int(st.id))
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


# ---------------------------------------------------------------- studios

## A new studio. Office floors are numbered from 1; the garage is floor 0.
func _new_studio(kind: String, floor_no: int = -1) -> Dictionary:
	var room: Dictionary = db.rooms[kind]
	var layout := []
	for f in room.start_layout:
		layout.append({"uid": _next_id(), "item": f.item, "x": float(f.x), "z": float(f.z), "rot": int(f.rot)})
	if floor_no < 0:
		floor_no = 1 if kind == "office" else 0
	var title: String = room.name if floor_no <= 1 else "%s floor %d" % [room.name, floor_no]
	return {"id": _next_id(), "kind": kind, "floor": floor_no, "name": title, "project": {}, "awaiting": "", "layout": layout, "rooms": []}


func _sid(studio_id: int) -> int:
	return int(state.active_studio) if studio_id < 0 else studio_id


## A studio by id; -1 means the one on screen.
func studio(studio_id: int = -1) -> Dictionary:
	var sid := _sid(studio_id)
	for st in state.studios:
		if int(st.id) == sid:
			return st
	return {}


func set_active_studio(studio_id: int) -> String:
	if studio(studio_id).is_empty():
		return "No such studio."
	state.active_studio = studio_id
	return ""


func has_office() -> bool:
	for st in state.studios:
		if st.kind == "office":
			return true
	return false


## "" when the office can be leased now, otherwise what is still missing.
func office_blocker() -> String:
	if has_office():
		return "You already have an office."
	var room: Dictionary = db.rooms.office
	var need_cash := price(float(room.unlock_cash))
	var missing := []
	if float(state.cash) < need_cash:
		missing.append("$%s in the bank" % _money(need_cash))
	if float(state.fans) < float(room.unlock_fans):
		missing.append("%s fans" % _money(float(room.unlock_fans)))
	if missing.is_empty():
		return ""
	return "An office needs " + " and ".join(missing) + "."


func office_lease_fee() -> float:
	return price(float(db.rooms.office.lease_fee))


## The office floors the studio rents, lowest first.
func office_floors() -> Array:
	var out := []
	for st in state.studios:
		if st.kind == "office":
			out.append(st)
	out.sort_custom(func(a, b): return int(a.get("floor", 1)) < int(b.get("floor", 1)))
	return out


## The number of the next office floor to rent, or 0 when there is none left.
func next_floor() -> int:
	var floors := office_floors()
	if floors.is_empty():
		return 0
	var n: int = int(floors[-1].get("floor", 1)) + 1
	return n if n <= int(db.rooms.office.get("max_floors", 1)) else 0


func _floor_terms(n: int) -> Dictionary:
	for f in db.rooms.office.get("floor_unlocks", []):
		if int(f.floor) == n:
			return f
	return {}


## "" when the next floor up can be rented now, otherwise why not.
func floor_blocker() -> String:
	if not has_office():
		return "Lease the office first."
	var n := next_floor()
	if n == 0:
		return "Every floor of the office is rented. A bigger move comes later, on the street."
	var terms := _floor_terms(n)
	var need_cash := price(float(terms.unlock_cash))
	var missing := []
	if float(state.cash) < need_cash:
		missing.append("$%s in the bank" % _money(need_cash))
	if float(state.fans) < float(terms.unlock_fans):
		missing.append("%s fans" % _money(float(terms.unlock_fans)))
	if missing.is_empty():
		return ""
	return "Floor %d needs " % n + " and ".join(missing) + "."


func floor_lease_fee() -> float:
	var terms := _floor_terms(next_floor())
	return price(float(terms.get("lease_fee", db.rooms.office.lease_fee)))


## Rents the next office floor up. It is the same size as the others, has the
## same rent, and runs as its own team. Returns "" or the reason it failed.
func rent_floor() -> String:
	var err := floor_blocker()
	if err != "":
		return err
	var n := next_floor()
	state.cash = float(state.cash) - floor_lease_fee()
	var st := _new_studio("office", n)
	state.studios.append(st)
	_log("%s rents floor %d of the office building for $%s a month." % [
		state.studio_name, n, _money(price(float(db.rooms.office.rent_month)))])
	return ""


## Leases an office. The garage stays open, so the studio can run two teams.
func open_office() -> String:
	var err := office_blocker()
	if err != "":
		return err
	state.cash = float(state.cash) - office_lease_fee()
	var office := _new_studio("office")
	state.studios.append(office)
	_log("%s leases an office for $%s a month. The garage stays open." % [
		state.studio_name, _money(price(float(db.rooms.office.rent_month)))])
	return ""


## The rotated footprint of a placed item, as [min_x, min_z, max_x, max_z].
func footprint(item_id: String, x: float, z: float, rot: int) -> Array:
	var f := db.furniture_item(item_id)
	var w: float = float(f.w)
	var d: float = float(f.d)
	if posmod(rot, 2) == 1:
		var tmp := w
		w = d
		d = tmp
	return [x - w / 2.0, z - d / 2.0, x + w / 2.0, z + d / 2.0]


static func _overlap(a: Array, b: Array) -> bool:
	return a[0] < b[2] - 0.001 and b[0] < a[2] - 0.001 and a[1] < b[3] - 0.001 and b[1] < a[3] - 0.001


## "" if the item fits there, otherwise why not. `ignore` skips one placed
## item, for moving it.
func placement_error(studio_id: int, item_id: String, x: float, z: float, rot: int, ignore := -1) -> String:
	var st := studio(studio_id)
	if db.furniture_item(item_id).is_empty():
		return "Unknown item."
	var room: Dictionary = db.rooms[st.kind]
	var r := footprint(item_id, x, z, rot)
	var bounds: Array = room.bounds
	if r[0] < float(bounds[0]) - 0.001 or r[1] < float(bounds[1]) - 0.001 or r[2] > float(bounds[2]) + 0.001 or r[3] > float(bounds[3]) + 0.001:
		return "That's outside the room."
	for blk in room.blocked:
		if _overlap(r, blk):
			return "Something fixed is in the way."
	for i in st.layout.size():
		if i == ignore:
			continue
		var f: Dictionary = st.layout[i]
		if _overlap(r, footprint(f.item, float(f.x), float(f.z), int(f.rot))):
			return "It would overlap the %s." % db.furniture_item(f.item).name.to_lower()
	for area in st.rooms:
		if not area.walls:
			continue
		if _overlap(r, area.rect) and not _inside(r, area.rect):
			return "It would go through the %s room's wall." % db.room_type(area.type).name
		if _overlap(r, door_rect(area)):
			return "That would block the door."
	if db.furniture_item(item_id).get("wall", false) and _wall_behind(st, r, rot) == "":
		return "Posters and awards hang on a wall: the back or left wall, or a walled room's."
	return ""


static func _inside(a: Array, b: Array) -> bool:
	return a[0] >= b[0] - 0.001 and a[1] >= b[1] - 0.001 and a[2] <= b[2] + 0.001 and a[3] <= b[3] + 0.001


## Which wall a wall item's back rests on ("" if none). Rotation 0 faces +z,
## backed by a wall along its min z; rotation 3 faces +x, backed along min x.
func _wall_behind(st: Dictionary, r: Array, rot: int) -> String:
	var bounds: Array = db.rooms[st.kind].bounds
	var rot4 := posmod(rot, 4)
	if rot4 == 0 and abs(r[1] - float(bounds[1])) < 0.06:
		return "back"
	if rot4 == 3 and abs(r[0] - float(bounds[0])) < 0.06:
		return "left"
	for room in st.rooms:
		if not room.walls or not _inside(r, room.rect):
			continue
		if rot4 == 0 and abs(r[1] - float(room.rect[1])) < 0.06:
			return "room"
		if rot4 == 3 and abs(r[0] - float(room.rect[0])) < 0.06:
			return "room"
	return ""


## Snaps a wall item near (x, z) onto the closest wall it can hang on.
## Returns [x, z, rot], or [] if no wall is close.
func wall_snap(studio_id: int, item_id: String, x: float, z: float) -> Array:
	var st := studio(studio_id)
	var f := db.furniture_item(item_id)
	var half_d: float = float(f.d) / 2.0
	var bounds: Array = db.rooms[st.kind].bounds
	var options := [[x, float(bounds[1]) + half_d, 0], [float(bounds[0]) + half_d, z, 3]]
	for room in st.rooms:
		if room.walls:
			options.append([x, float(room.rect[1]) + half_d, 0])
			options.append([float(room.rect[0]) + half_d, z, 3])
	var best := []
	var best_d := 1.2
	for o in options:
		var d: float = abs(float(o[0]) - x) + abs(float(o[1]) - z)
		if d < best_d and _wall_behind(st, footprint(item_id, float(o[0]), float(o[1]), int(o[2])), int(o[2])) != "":
			best_d = d
			best = o
	return best


func furniture_price(item_id: String) -> float:
	var f := db.furniture_item(item_id)
	var cost := float(f.get("cost", 0.0))
	if f.get("seat", false):
		cost += float(db.computer_for(year()).cost)
	return price(cost)


func buy_furniture(studio_id: int, item_id: String, x: float, z: float, rot: int) -> String:
	var st := studio(studio_id)
	if st.is_empty():
		return "No such studio."
	var f := db.furniture_item(item_id)
	if f.is_empty():
		return "Unknown item."
	if f.get("seat", false) and capacity(int(st.id)) >= int(db.rooms[st.kind].max_desks):
		return "The %s has room for %d desks at most." % [st.name.to_lower(), int(db.rooms[st.kind].max_desks)]
	var err := placement_error(int(st.id), item_id, x, z, rot)
	if err != "":
		return err
	var cost := furniture_price(item_id)
	if float(state.cash) < cost:
		return "Not enough money for that."
	state.cash = float(state.cash) - cost
	st.layout.append({"uid": _next_id(), "item": item_id, "x": x, "z": z, "rot": posmod(rot, 4)})
	_seat_all(int(st.id))
	return ""


func move_furniture(studio_id: int, index: int, x: float, z: float, rot: int) -> String:
	var st := studio(studio_id)
	if index < 0 or index >= st.layout.size():
		return "Nothing there."
	var f: Dictionary = st.layout[index]
	var err := placement_error(int(st.id), f.item, x, z, rot, index)
	if err != "":
		return err
	f.x = x
	f.z = z
	f.rot = posmod(rot, 4)
	return ""


## Sells an item back for part of its base price. A desk someone sits at
## can't be sold.
func sell_furniture(studio_id: int, index: int) -> String:
	var st := studio(studio_id)
	if index < 0 or index >= st.layout.size():
		return "Nothing there."
	var f: Dictionary = st.layout[index]
	var item := db.furniture_item(f.item)
	if item.get("seat", false):
		for p in staff_in(int(st.id)):
			if int(p.desk) == int(f.uid):
				if free_seats(int(st.id)) <= 0:
					return "Someone works at that desk. Move them first."
	st.layout.remove_at(index)
	state.cash = float(state.cash) + price(float(item.cost)) * float(item.sell_back)
	for p in staff_in(int(st.id)):
		if int(p.desk) == int(f.uid):
			p.desk = -1
	_seat_all(int(st.id))
	return ""


## Index of the placed item under a floor point, or -1.
func furniture_at(studio_id: int, x: float, z: float) -> int:
	var st := studio(studio_id)
	for i in range(st.layout.size() - 1, -1, -1):
		var f: Dictionary = st.layout[i]
		var r := footprint(f.item, float(f.x), float(f.z), int(f.rot))
		if x >= r[0] and x <= r[2] and z >= r[1] and z <= r[3]:
			return i
	return -1


## Every desk gets the new kind of computer when one comes out, paid for
## automatically, so the player never has to buy them one by one.
func _check_computers() -> void:
	var c := db.computer_for(year())
	if c.name == state.computer:
		return
	state.computer = c.name
	var desks := 0
	for st in state.studios:
		desks += capacity(int(st.id))
	var cost := price(float(c.cost)) * desks
	state.cash = float(state.cash) - cost
	_log("New computers on every desk: %s (+%d%% output) for $%s." % [c.name, int(round((float(c.output) - 1.0) * 100.0)), _money(cost)])


func computer_output() -> float:
	return float(db.computer_for(year()).output)


# ---------------------------------------------------------------- rooms and seats

## Desks in a studio, up to what the room allows, in placement order.
func desks(studio_id: int = -1) -> Array:
	var st := studio(studio_id)
	var out := []
	if st.is_empty():
		return out
	for f in st.layout:
		if db.furniture_item(f.item).get("seat", false) and out.size() < int(db.rooms[st.kind].max_desks):
			out.append(f)
	return out


## Gives everyone in a studio a desk: people keep theirs, others take the
## first free one.
func _seat_all(studio_id: int) -> void:
	var list := desks(studio_id)
	var taken := {}
	var valid := {}
	for f in list:
		valid[int(f.uid)] = true
	for p in staff_in(studio_id):
		if valid.has(int(p.get("desk", -1))) and not taken.has(int(p.desk)):
			taken[int(p.desk)] = true
		else:
			p.desk = -1
	for p in staff_in(studio_id):
		if int(p.desk) >= 0:
			continue
		for f in list:
			if not taken.has(int(f.uid)):
				p.desk = int(f.uid)
				taken[int(f.uid)] = true
				break


func _item_by_uid(st: Dictionary, uid: int) -> Dictionary:
	for f in st.layout:
		if int(f.get("uid", -1)) == uid:
			return f
	return {}


## The room a point is in, or {}.
func room_at(studio_id: int, x: float, z: float) -> Dictionary:
	var st := studio(studio_id)
	for room in st.get("rooms", []):
		var r: Array = room.rect
		if x >= r[0] and x <= r[2] and z >= r[1] and z <= r[3]:
			return room
	return {}


## The room a person's desk stands in, or {} on the open floor.
func room_of(p: Dictionary) -> Dictionary:
	var st := studio(int(p.studio))
	var f := _item_by_uid(st, int(p.get("desk", -1)))
	if f.is_empty():
		return {}
	return room_at(int(st.id), float(f.x), float(f.z))


## What a person actually works on: their room's job, or their own on the
## open floor.
func job_of(p: Dictionary) -> String:
	var room := room_of(p)
	if not room.is_empty():
		return str(db.room_type(room.type).job)
	return str(p.get("job", "both"))


## Moves a person to a free desk in a room (room_id -1: the open floor).
func seat_in_room(staff_id: int, room_id: int) -> String:
	for p in state.staff:
		if int(p.id) != staff_id:
			continue
		var sid := int(p.studio)
		var taken := {}
		for q in staff_in(sid):
			taken[int(q.desk)] = true
		for f in desks(sid):
			if taken.has(int(f.uid)):
				continue
			var room := room_at(sid, float(f.x), float(f.z))
			if (room_id < 0 and room.is_empty()) or (not room.is_empty() and int(room.id) == room_id):
				p.desk = int(f.uid)
				return ""
		return "No free desk there. Buy one in build mode."
	return "No such person."


## Free desks in a room (room_id -1: open floor).
func free_desks_in(studio_id: int, room_id: int) -> int:
	var taken := {}
	for q in staff_in(studio_id):
		taken[int(q.desk)] = true
	var n := 0
	for f in desks(studio_id):
		if taken.has(int(f.uid)):
			continue
		var room := room_at(studio_id, float(f.x), float(f.z))
		if (room_id < 0 and room.is_empty()) or (not room.is_empty() and int(room.id) == room_id):
			n += 1
	return n


## Marks an area of the office as a room of a type. Areas snap to 0.25 m.
func create_room(studio_id: int, type_id: String, rect: Array) -> String:
	var st := studio(studio_id)
	if st.is_empty():
		return "No such studio."
	if st.kind == "garage":
		return "The garage is one open space. Rooms need an office."
	if db.room_type(type_id).is_empty():
		return "Unknown room type."
	var r := [min(rect[0], rect[2]), min(rect[1], rect[3]), max(rect[0], rect[2]), max(rect[1], rect[3])]
	var min_size: float = float(db.studio_rules.room_min_size)
	if r[2] - r[0] < min_size or r[3] - r[1] < min_size:
		return "A room needs to be at least %.1f by %.1f metres." % [min_size, min_size]
	var bounds: Array = db.rooms[st.kind].bounds
	if not _inside(r, bounds):
		return "That's outside the office."
	for other in st.rooms:
		if _overlap(r, other.rect):
			return "It would overlap the %s room." % db.room_type(other.type).name
	st.rooms.append({"id": _next_id(), "type": type_id, "rect": r, "walls": false})
	return ""


func studio_room(studio_id: int, room_id: int) -> Dictionary:
	for room in studio(studio_id).get("rooms", []):
		if int(room.id) == room_id:
			return room
	return {}


func set_room_type(studio_id: int, room_id: int, type_id: String) -> String:
	var room := studio_room(studio_id, room_id)
	if room.is_empty() or db.room_type(type_id).is_empty():
		return "No such room."
	room.type = type_id
	return ""


func delete_room(studio_id: int, room_id: int) -> String:
	var st := studio(studio_id)
	var room := studio_room(studio_id, room_id)
	if room.is_empty():
		return "No such room."
	if room.walls:
		var err := remove_walls(studio_id, room_id)
		if err != "":
			return err
	st.rooms.erase(room)
	return ""


func wall_price(room: Dictionary) -> float:
	var r: Array = room.rect
	var perimeter: float = 2.0 * ((r[2] - r[0]) + (r[3] - r[1]))
	return price(float(db.studio_rules.wall_cost_per_m) * perimeter)


## The doorway of a walled room: a gap in the middle of its front (+z) wall,
## kept clear on both sides.
func door_rect(room: Dictionary) -> Array:
	var r: Array = room.rect
	var mid: float = (r[0] + r[2]) / 2.0
	var half: float = float(db.studio_rules.door_width) / 2.0
	return [mid - half, r[3] - 0.5, mid + half, r[3] + 0.5]


func build_walls(studio_id: int, room_id: int) -> String:
	var st := studio(studio_id)
	var room := studio_room(studio_id, room_id)
	if room.is_empty():
		return "No such room."
	if room.walls:
		return "That room already has walls."
	for f in st.layout:
		var fr := footprint(f.item, float(f.x), float(f.z), int(f.rot))
		if _overlap(fr, room.rect) and not _inside(fr, room.rect):
			return "The %s is in the way of the wall. Move it first." % db.furniture_item(f.item).name.to_lower()
		if _overlap(fr, door_rect(room)):
			return "The %s is in the way of the door. Move it first." % db.furniture_item(f.item).name.to_lower()
	var cost := wall_price(room)
	if float(state.cash) < cost:
		return "Walls for that room cost $%s." % _money(cost)
	state.cash = float(state.cash) - cost
	room.walls = true
	return ""


func remove_walls(studio_id: int, room_id: int) -> String:
	var st := studio(studio_id)
	var room := studio_room(studio_id, room_id)
	if room.is_empty() or not room.walls:
		return "That room has no walls."
	room.walls = false
	for f in st.layout:
		if db.furniture_item(f.item).get("wall", false) and _wall_behind(st, footprint(f.item, float(f.x), float(f.z), int(f.rot)), int(f.rot)) == "":
			room.walls = true
			return "Take the posters and awards off its walls first."
	return ""


# ---------------------------------------------------------------- awards

func _award(kind: String, game: Dictionary) -> void:
	var name := "%s: %s" % [kind, game.title]
	for a in state.awards:
		if a.name == name:
			return
	state.awards.append({"name": name, "kind": kind, "game": game.title, "year": year()})
	_log("Award! %s. Hang it on an awards wall." % name)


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

## The game a studio is making ({} if none); -1 means the studio on screen.
func project(studio_id: int = -1) -> Dictionary:
	var st := studio(studio_id)
	return {} if st.is_empty() else st.project


## What a studio waits on: "effort", "release" or "" while it works.
func awaiting(studio_id: int = -1) -> String:
	var st := studio(studio_id)
	return "" if st.is_empty() else str(st.awaiting)


## True when any studio needs a decision, so the clock should stop.
func any_awaiting() -> bool:
	for st in state.studios:
		if st.awaiting != "":
			return true
	return false


func start_project(title: String, topic_id: String, genre_id: String, platform_id: String, size_id: String, studio_id: int = -1) -> String:
	var st := studio(studio_id)
	if st.is_empty():
		return "No such studio."
	if not st.project.is_empty():
		return "This studio is already making a game."
	if staff_in(int(st.id)).is_empty():
		return "Nobody works in the %s yet." % st.name.to_lower()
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
	st.project = {
		"title": title.strip_edges(),
		"topic": topic_id, "genre": genre_id, "platform": platform_id, "size": size_id,
		"stage": "dev", "phase": 0, "week_in_phase": 0,
		"effort": [[], [], []],
		"points": points,
		"design": 0.0, "tech": 0.0, "bugs": 0.0,
		"weeks": 0, "polish_left": 0,
		"started": date_text(),
	}
	st.awaiting = "effort"
	_log("Work begins on %s in the %s." % [st.project.title, st.name.to_lower()])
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
func set_effort(shares: Array, studio_id: int = -1) -> String:
	var st := studio(studio_id)
	if st.is_empty() or st.awaiting != "effort":
		return "No phase is waiting to start."
	var total := 0.0
	for v in shares:
		total += max(float(v), 0.0)
	if shares.size() != 3 or total <= 0.0:
		return "Give three effort values, not all zero."
	var norm := []
	for v in shares:
		norm.append(max(float(v), 0.0) / total)
	st.project.effort[int(st.project.phase)] = norm
	st.awaiting = ""
	return ""


## True when the job is the thing this person is best at.
static func _job_matches(s: Dictionary, job: String) -> bool:
	if job == "design":
		return float(s.design) >= float(s.tech)
	if job == "tech":
		return float(s.tech) >= float(s.design)
	return false


## Weekly design and tech points from the people on a studio's game. A
## specialist puts all their time into one kind of work; "both" splits it.
func _team_output(st: Dictionary) -> Dictionary:
	var b := db.balance
	var base: float = float(b.base_output_week) * computer_output()
	var spec: float = float(b.specialist_output)
	var bonus: float = float(b.job_match_bonus)
	var d := 0.0
	var t := 0.0
	for s in staff_in(int(st.id)):
		var job := job_of(s)
		var m: float = bonus if _job_matches(s, job) else 1.0
		match job:
			"both":
				d += float(s.design) / 30.0 * base
				t += float(s.tech) / 30.0 * base
			"design":
				d += float(s.design) / 30.0 * base * spec * m
			"tech":
				t += float(s.tech) / 30.0 * base * spec * m
	return {"design": d, "tech": t * _research_mult("tech_mult")}


## Bugs fixed in a week. People on Polish fix bugs all through development;
## in the polish stage everyone on the game fixes bugs.
func _bug_fixing(st: Dictionary, polish_stage: bool) -> float:
	var out := 0.0
	var per: float = float(db.balance.polish_bugs_week) * computer_output()
	for s in staff_in(int(st.id)):
		var job := job_of(s)
		if job == "research":
			continue
		if job == "polish":
			out += per * float(s.tech) / 30.0 * float(db.balance.job_match_bonus)
		elif polish_stage:
			out += per * float(s.tech) / 30.0
	return out


## People on the game: everyone in the studio except researchers.
func _workers(st: Dictionary) -> Array:
	return staff_in(int(st.id)).filter(func(s): return job_of(s) != "research")


func _avg_tech(st: Dictionary) -> float:
	var t := 0.0
	var n := 0
	for s in _workers(st):
		if job_of(s) == "both" or job_of(s) == "tech":
			t += float(s.tech)
			n += 1
	return t / n if n > 0 else 30.0


## Research points from people on the Research job, wherever they work.
func _research_tick() -> void:
	var per: float = float(db.balance.research_rp_week)
	for s in state.staff:
		if job_of(s) == "research":
			state.rp = float(state.rp) + per * (float(s.design) + float(s.tech)) / 60.0 * computer_output()


func _dev_tick(st: Dictionary) -> void:
	var p: Dictionary = st.project
	state.cash -= price(float(db.balance.dev_cost_week)) * _workers(st).size()
	p.weeks = int(p.weeks) + 1
	if p.stage == "polish":
		p.bugs = max(0.0, float(p.bugs) - _bug_fixing(st, true))
		p.polish_left = int(p.polish_left) - 1
		if int(p.polish_left) <= 0:
			p.stage = "done"
			st.awaiting = "release"
		return

	var out := _team_output(st)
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
	p.bugs = float(p.bugs) + tech_this_week * 0.08 * (30.0 / max(_avg_tech(st), 5.0)) * _research_mult("bug_mult")
	p.bugs = max(0.0, float(p.bugs) - _bug_fixing(st, false))

	p.week_in_phase = int(p.week_in_phase) + 1
	var per_phase: int = int(db.balance.sizes[p.size].weeks_per_phase)
	if int(p.week_in_phase) >= per_phase:
		p.week_in_phase = 0
		p.phase = phase + 1
		if int(p.phase) >= 3:
			p.stage = "done"
			st.awaiting = "release"
			_log("%s is finished. Polish it or release it." % p.title)
		else:
			st.awaiting = "effort"


func project_progress(studio_id: int = -1) -> float:
	var p := project(studio_id)
	if p.is_empty():
		return 0.0
	var per_phase: int = int(db.balance.sizes[p.size].weeks_per_phase)
	if p.stage != "dev":
		return 1.0
	return (float(p.phase) * per_phase + float(p.week_in_phase)) / (3.0 * per_phase)


func polish(weeks: int, studio_id: int = -1) -> String:
	var st := studio(studio_id)
	if st.is_empty() or st.awaiting != "release":
		return "The game isn't finished yet."
	st.project.stage = "polish"
	st.project.polish_left = max(weeks, 1)
	st.awaiting = ""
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


func release(marketing_index: int = 0, studio_id: int = -1) -> Dictionary:
	var st := studio(studio_id)
	if st.is_empty() or st.awaiting != "release":
		return {"error": "The game isn't ready to release."}
	if not available_marketing().has(marketing_index):
		return {"error": "That marketing option isn't available."}
	var mk: Dictionary = db.balance.marketing[marketing_index]
	var mk_cost := price(float(mk.cost))
	if state.cash < mk_cost:
		return {"error": "Not enough money for that marketing."}
	state.cash -= mk_cost

	var p: Dictionary = st.project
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
	# Skills grow with the work each person did on this game.
	var growth := {"both": [1.0, 1.0], "design": [1.4, 0.3], "tech": [0.3, 1.4], "polish": [0.2, 0.9], "research": [0.0, 0.0]}
	for s in staff_in(int(st.id)):
		var grow: float = float(b.skill_growth)
		var g: Array = growth.get(job_of(s), [1.0, 1.0])
		s.design = float(s.design) + grow * g[0] * (1.0 - float(s.design) / 100.0) * rng.randf_range(0.7, 1.3)
		s.tech = float(s.tech) + grow * g[1] * (1.0 - float(s.tech) / 100.0) * rng.randf_range(0.7, 1.3)

	st.project = {}
	st.awaiting = ""
	if avg >= float(b.award_score):
		_award("Critics' Choice", game)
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
		if float(g.units) >= float(db.balance.award_units):
			_award("Hit", g)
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
	var version := int(data.get("version", 0))
	if version == 1:
		_migrate_v1(data)
		version = 2
	if version == 2:
		_migrate_v2(data)
		version = 3
	if version == 3:
		_migrate_v3(data)
	elif version != SAVE_VERSION:
		return "That save comes from a different version of the game."
	rng.seed = int(data.seed)
	if data.has("rng_state"):
		rng.state = int(str(data.rng_state))
		data.erase("rng_state")
	state = data
	return ""


## Slice 0.1 saves had one garage and one project on the top level.
func _migrate_v1(data: Dictionary) -> void:
	var room: Dictionary = db.rooms.garage
	var layout := []
	for f in room.start_layout:
		layout.append({"item": f.item, "x": float(f.x), "z": float(f.z), "rot": int(f.rot)})
	var gid: int = int(data.next_id)
	data.next_id = gid + 1
	data.studios = [{"id": gid, "kind": "garage", "name": room.name, "project": data.get("project", {}), "awaiting": data.get("awaiting", ""), "layout": layout}]
	data.erase("project")
	data.erase("awaiting")
	data.active_studio = gid
	var y := int(Time.get_datetime_dict_from_unix_time(int(data.unix)).year)
	data.computer = db.computer_for(y).name
	for s in data.staff:
		s.studio = gid
		s.job = "both"
	data.version = 2


## Slice 0.2 saves before rooms: furniture gets ids, studios get rooms, and
## everyone is seated.
func _migrate_v2(data: Dictionary) -> void:
	state = data
	for st in data.studios:
		st.rooms = st.get("rooms", [])
		for f in st.layout:
			if not f.has("uid"):
				f.uid = _next_id()
	for p in data.staff:
		p.desk = -1
	for st in data.studios:
		_seat_all(int(st.id))
	data.awards = data.get("awards", [])
	data.version = 3


## Saves before office floors: the office is floor 1.
func _migrate_v3(data: Dictionary) -> void:
	for st in data.studios:
		st.floor = 1 if st.kind == "office" else 0
	data.version = SAVE_VERSION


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
