module vsql

// ISO/IEC 9075-2:2023, 8.1, <predicate>
//
// This file contains the predicates, which are conditions that give a boolean
// value.

type Predicate = BetweenPredicate
	| CharacterLikePredicate
	| ComparisonPredicate
	| DistinctPredicate
	| ExistsPredicate
	| InPredicate
	| JsonExistsPredicate
	| JsonPredicate
	| MatchPredicate
	| NormalizedPredicate
	| NullPredicate
	| OverlapsPredicate
	| QuantifiedComparisonPredicate
	| RegexLikePredicate
	| SimilarPredicate
	| UniquePredicate

fn (e Predicate) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e Predicate) pstr_unfolded(params map[string]Value) string {
	return match e {
		ComparisonPredicate, BetweenPredicate, InPredicate, CharacterLikePredicate,
		SimilarPredicate, NullPredicate, QuantifiedComparisonPredicate, ExistsPredicate,
		UniquePredicate, DistinctPredicate, OverlapsPredicate, MatchPredicate, JsonExistsPredicate,
		JsonPredicate, NormalizedPredicate, RegexLikePredicate {
			e.pstr(params)
		}
	}
}

fn (e Predicate) compile(mut c Compiler) !BoundExpr {
	compiled := e.compile_unfolded(mut c)!
	if value := c.start_fold(compiled) {
		c.keep_fold(e.pstr(c.folds), value)
	}

	return compiled
}

fn (e Predicate) compile_unfolded(mut c Compiler) !BoundExpr {
	// Only a comparison or BETWEEN of this predicate can be retrospectively
	// deterministic, not a comparison in a CASE that is one of its comparands.
	// A quantified comparison cannot be retrospectively deterministic, because
	// a CHECK cannot contain a subquery (Feature F671).
	retrospective := c.clause == .check_condition
	clause := c.leave_check_condition()
	defer {
		c.clause = clause
	}

	match e {
		ComparisonPredicate {
			return e.compile_comparison(mut c, retrospective)!
		}
		BetweenPredicate {
			return e.compile_between(mut c, retrospective)!
		}
		InPredicate, CharacterLikePredicate, SimilarPredicate, NullPredicate,
		QuantifiedComparisonPredicate, ExistsPredicate, UniquePredicate, DistinctPredicate,
		OverlapsPredicate, MatchPredicate, JsonExistsPredicate, JsonPredicate,
		NormalizedPredicate, RegexLikePredicate {
			return e.compile(mut c)!
		}
	}
}

// predicate_part_2 is the remaining part of a <predicate>, after its row value
// predicand (left). left is also the case operand of a <when operand> (see
// when_operand). The left of a LIKE that is not a column needs F281, but not
// in a <when operand> (see flag_simple_case). Thus, it is flagged only if
// check_left is true.
fn (mut p Parser) predicate_part_2(left RowValueConstructorPredicand, check_left bool) !Predicate {
	match p.peek() {
		token_is, token_format {
			if p.at_json_predicate() {
				return Predicate(p.json_predicate_part_2(left)!)
			}
			if p.peek_at(1) == token_distinct
				|| (p.peek_at(1) == token_not && p.peek_at(2) == token_distinct) {
				return Predicate(p.distinct_predicate_part_2(left)!)
			}
			if p.at_normalized_predicate() {
				return Predicate(p.normalized_predicate_part_2(left)!)
			}
			return Predicate(p.null_predicate_part_2(left)!)
		}
		token_between {
			return Predicate(p.between_predicate_part_2(left)!)
		}
		token_in {
			return Predicate(p.in_predicate_part_2(left)!)
		}
		token_like, token_operator_ilike {
			return Predicate(p.character_like_predicate_part_2(left, check_left)!)
		}
		token_similar {
			return Predicate(p.similar_predicate_part_2(left)!)
		}
		token_like_regex {
			return Predicate(p.regex_like_predicate_part_2(left)!)
		}
		token_match {
			return Predicate(p.match_predicate_part_2(left)!)
		}
		token_overlaps {
			return Predicate(p.overlaps_predicate_part_2(left)!)
		}
		token_not {
			match p.peek_at(1) {
				token_between {
					return Predicate(p.between_predicate_part_2(left)!)
				}
				token_in {
					return Predicate(p.in_predicate_part_2(left)!)
				}
				token_like, token_operator_ilike {
					return Predicate(p.character_like_predicate_part_2(left, check_left)!)
				}
				token_similar {
					return Predicate(p.similar_predicate_part_2(left)!)
				}
				token_like_regex {
					return Predicate(p.regex_like_predicate_part_2(left)!)
				}
				else {
					return unhandled()
				}
			}
		}
		else {
			return p.comparison_predicate_part_2(left)!
		}
	}
}
