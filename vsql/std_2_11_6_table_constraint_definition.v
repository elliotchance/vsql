// ISO/IEC 9075-2:2023, 11.6, <table constraint definition>

module vsql

// table_constraint_definition is a <table constraint definition>, with a
// <constraint name definition> or not, and any number of constraint
// characteristics.
fn (mut p Parser) table_constraint_definition() !TableElement {
	mut name := Identifier{}
	if p.accept(token_constraint) {
		name = p.constraint_name()!
	}
	element := match p.peek() {
		token_unique, token_primary {
			TableElement(UniqueConstraintDefinition{
				...p.unique_constraint_definition()!
				name: name
			})
		}
		token_foreign {
			TableElement(ReferentialConstraintDefinition{
				...p.referential_constraint_definition()!
				name: name
			})
		}
		else {
			TableElement(CheckConstraintDefinition{
				...p.check_constraint_definition()!
				name: name
			})
		}
	}
	if !p.at_constraint_characteristic() {
		return element
	}
	mut elements := []TableElement{}
	elements << element
	for p.at_constraint_characteristic() {
		clause := p.constraint_characteristic()!
		elements = with_constraint_characteristic(elements, clause)!
	}

	return elements[0]
}
