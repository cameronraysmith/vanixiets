# LinkML for outside vocabularies

Read this when a project binds its data to outside vocabularies, or chooses LinkML to generate its table schemas.
Both are optional: the pattern requires one Arrow schema authority for each table and does not say where it comes from.

## What LinkML adds

LinkML describes classes and their slots in YAML that a curator can read and edit.
It binds them to ontology terms through `class_uri`, `slot_uri` and enumerations of identifiers, and it generates OWL, SHACL and RDF from the same file.
No type system carries this information, which is why it is curated and not derived.

LinkML does not carry sum types with exhaustiveness checks well, so domain types do not go through it.

## From schema to bindings

Generation runs one way:

- `schema/` holds the schema written by hand, with its prefixes, imports, classes, slots and enumerations.
- `datamodel/` holds what the generators emit from it, such as pydantic models (`gen-pydantic`) and Python dataclasses, and is never edited by hand.

One schema gives many more outputs on request, among them JSON Schema, SQL, TypeScript, protobuf and SHACL.
To take in an outside source, first write the schema you expect of it, then regenerate.

## Joining it to the rest

- **LinkML as the overlay only.** The Arrow schema has another authority, and the overlay adds meaning to its columns. A check fails when the overlay names a column the schema does not have.
- **LinkML as the table authority.** The Arrow schema is generated from it, which needs a step of the project's own if the generators do not emit Arrow, and every other row type is checked against that one Arrow schema. LinkML is then still downstream of the specification, never the structural source of truth.

In both cases a conformance test on generated cases shows that the published schema accepts exactly what the model writes, and reads it back unchanged.
That test covers form. Whether a term was the right one for a column is for a curator to judge.
