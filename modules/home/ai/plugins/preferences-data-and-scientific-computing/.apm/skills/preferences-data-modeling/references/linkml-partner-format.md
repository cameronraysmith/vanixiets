# LinkML for a partner's format

Read this when a partner needs a format that the project does not write itself.
LinkML has no other role.

## What LinkML adds

LinkML describes classes and their slots in YAML that a curator can read and edit.
It binds them to ontology terms through `class_uri`, `slot_uri` and enumerations of identifiers, and it generates OWL, SHACL and RDF from the same file.
Domain types do not go through it, because it does not carry alternatives with checks for completeness well.

Generation runs one way: `schema/` holds the schema written by hand, and `datamodel/` holds what the generators emit from it and is never edited by hand.

## Joining it to the tables

LinkML generates the format the partner needs from that schema.
The Arrow schema stays written by hand and is the table's authority, and a check fails when the generated format and that schema disagree.
A conformance test on generated cases shows that the published schema accepts exactly what the model writes, and reads it back unchanged.
That test covers form, never whether a term was the right one for a column.
