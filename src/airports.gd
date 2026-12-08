extends RefCounted
## Campaign pressure comes from arrival cadence, load, and available gates.

const STAGES: Array[Dictionary] = [
	{"name":"Meadowport","region":"River valley","tip":"Earn credits to open a spare gate.","start_gates":2,"max_gates":3,"flights":4,"goal":3,"duration":100.0,"spacing":16.0,"load":4,"wave":1.55,"accent":"#92e2be","weather":"Clear skies","bag_mix":2},
	{"name":"Lantern Coast","region":"Coast","tip":"Most travellers bring a bag.","start_gates":2,"max_gates":3,"flights":5,"goal":4,"duration":105.0,"spacing":15.0,"load":5,"wave":1.45,"accent":"#6dd9d4","weather":"Sea haze","bag_mix":3},
	{"name":"Red Mesa","region":"Desert","tip":"Inbound planes often arrive in pairs.","start_gates":2,"max_gates":4,"flights":6,"goal":5,"duration":106.0,"spacing":11.0,"load":4,"wave":1.35,"accent":"#ffba92","weather":"Desert sun","bag_mix":2},
	{"name":"Alderfield","region":"Woodland","tip":"Carry-ons fill the security line fast.","start_gates":3,"max_gates":4,"flights":7,"goal":5,"duration":110.0,"spacing":13.0,"load":5,"wave":1.17,"accent":"#aee590","weather":"Overcast","bag_mix":1},
	{"name":"Silverpass","region":"Highlands","tip":"Planes take longer to unload here.","start_gates":2,"max_gates":4,"flights":7,"goal":6,"duration":123.0,"spacing":14.0,"load":6,"wave":1.32,"accent":"#b6d7ff","weather":"Light flurries","bag_mix":2},
	{"name":"Harborside","region":"Island","tip":"The airport express brings a big passenger wave.","start_gates":3,"max_gates":5,"flights":8,"goal":6,"duration":123.0,"spacing":10.0,"load":5,"wave":1.05,"accent":"#83edd2","weather":"Tropical sun","bag_mix":2,"rail_interval":26.0},
	{"name":"Ember Junction","region":"Industrial belt","tip":"Big flights and checked bags share the concourse.","start_gates":3,"max_gates":5,"flights":9,"goal":7,"duration":134.0,"spacing":10.5,"load":6,"wave":1.10,"accent":"#ffae98","weather":"Amber dusk","bag_mix":3},
	{"name":"Northglass","region":"Northern tundra","tip":"Leave room for longer cold-weather unloads.","start_gates":3,"max_gates":5,"flights":10,"goal":8,"duration":145.0,"spacing":11.0,"load":7,"wave":1.18,"accent":"#aeccff","weather":"Polar twilight","bag_mix":2},
	{"name":"Meridian Crown","region":"Capital","tip":"Use four starting gates to absorb arrival pairs.","start_gates":4,"max_gates":6,"flights":11,"goal":9,"duration":151.0,"spacing":9.0,"load":7,"wave":0.98,"accent":"#e2c4ff","weather":"City lights","bag_mix":1,"rail_interval":19.0},
	{"name":"Atlas Exchange","region":"Global hub","tip":"Fastest waves, largest planes, and up to six gates.","start_gates":4,"max_gates":6,"flights":12,"goal":10,"duration":165.0,"spacing":8.0,"load":8,"wave":0.90,"accent":"#ffd384","weather":"Golden dawn","bag_mix":2,"rail_interval":15.0},
]

static func stage(index: int) -> Dictionary:
	return STAGES[clampi(index, 0, STAGES.size() - 1)].duplicate(true)
