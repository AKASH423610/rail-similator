extends RefCounted
## Longitudinal train dynamics. Figures are approximate public values, not official railway data.

const TRAINS := {
	"express": {"label": "Express: WAP-7 type + LHB type coaches", "loco": "wap7", "car": "lhb",
		"loco_t": 123.0, "car_t": 48.0, "car_len": 24.0, "loco_len": 20.6, "power_kw": 4500.0,
		"te_kn": 322.0, "vmax": 130.0, "decel": 0.8, "lag": 3.0, "coaches": 12},
	"vb": {"label": "Vande Bharat inspired trainset (8 cars)", "loco": "vb_head", "car": "vb_coach",
		"loco_t": 55.0, "car_t": 52.0, "car_len": 24.0, "loco_len": 24.0, "power_kw": 3200.0,
		"te_kn": 380.0, "vmax": 160.0, "decel": 1.0, "lag": 1.0, "coaches": 7},
	"diesel": {"label": "Passenger: WDM-3A type diesel + coaches", "loco": "wdm3a", "car": "lhb_blue",
		"loco_t": 117.0, "car_t": 48.0, "car_len": 24.0, "loco_len": 17.8, "power_kw": 1950.0,
		"te_kn": 300.0, "vmax": 110.0, "decel": 0.7, "lag": 3.5, "coaches": 10},
	"goods": {"label": "Freight: WAG-9 type + loaded wagons", "loco": "wag9", "car": "wagon",
		"loco_t": 123.0, "car_t": 80.0, "car_len": 10.6, "loco_len": 20.6, "power_kw": 4500.0,
		"te_kn": 460.0, "vmax": 80.0, "decel": 0.45, "lag": 7.0, "coaches": 40},
}
const BRAKE_STEPS := [0.0, 0.25, 0.45, 0.65, 0.85, 1.3]   # last step is emergency

var spec: Dictionary
var cars := 10
var mass_t := 0.0
var v := 0.0              # m/s
var s := 0.0              # front of train, metres along route
var throttle := 0         # 0..8
var brake := 4            # 0..5
var brake_force := 0.0    # fraction actually applied (air brake lag)

func setup(kind: String, coach_count: int) -> void:
	spec = TRAINS[kind]
	cars = coach_count
	mass_t = spec.loco_t + spec.car_t * cars
	brake_force = BRAKE_STEPS[brake]

func total_length() -> float:
	return spec.loco_len + spec.car_len * cars

func resistance_n() -> float:
	var kmh := v * 3.6
	return mass_t * 9.81 * (1.3 + 0.005 * kmh + 0.00025 * kmh * kmh)

func tractive_n() -> float:
	if brake > 0 or v * 3.6 >= spec.vmax:
		return 0.0
	var frac := throttle / 8.0
	return minf(spec.te_kn * 1000.0 * frac, spec.power_kw * 1000.0 * frac / maxf(v, 1.0))

func step(dt: float) -> void:
	brake_force = lerpf(brake_force, BRAKE_STEPS[brake], 1.0 - exp(-dt / spec.lag))
	var drive := tractive_n() / (mass_t * 1000.0)
	var oppose: float = resistance_n() / (mass_t * 1000.0) + brake_force * spec.decel
	var nv := v + (drive - oppose) * dt
	nv = maxf(nv, 0.0)
	s += (v + nv) * 0.5 * dt
	v = nv
