// cost_weights.v is made by scripts/calibrate-costs.v (make calibrate-costs
// WRITE=1). Do not change it by hand.
module vsql

// default_cost_weights are the weights of the work of a step that a new
// catalog starts with, and that SET COSTS ... TO DEFAULT puts back (see
// CostWeights). A row read is 1, which took 152.6 nanoseconds.
const default_cost_weights = CostWeights{
	rows:             0.200352
	loops:            0.000000
	rows_read:        1.000000
	pages_read:       2.246824
	evaluations:      0.302053
	hash_probes:      1.511243
	sort_comparisons: 0.180698
}
