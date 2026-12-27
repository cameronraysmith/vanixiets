# LinkML for outside vocabularies

Read this when a project binds its data to outside vocabularies, or has to give a partner a format that it does not write itself.
Neither is needed otherwise.

## What LinkML adds

LinkML describes classes and their slots in YAML that a curator can read and edit.
It binds them to ontology terms through `class_uri`, `slot_uri` and enumerations of identifiers, and it generates OWL, SHACL and RDF from the same file.
Domain types do not go through it, because it does not carry alternatives with checks for completeness well.

Generation runs one way: `schema/` holds the schema written by hand, and `datamodel/` holds what the generators emit from it, such as pydantic models (`gen-pydantic`), and is never edited by hand.
To take in an outside source, first write the schema you expect of it, then regenerate.

## Joining it to the tables

- **For meaning only.** The Arrow schema is written elsewhere, and LinkML adds meaning to its columns. A check fails when it names a column the schema does not have.
- **For a partner's format.** LinkML generates the format the partner needs from the same file. The Arrow schema stays written by hand and is the table's authority, and a check fails when the generated format and that schema disagree.

In both cases a conformance test on generated cases shows that the published schema accepts exactly what the model writes, and reads it back unchanged.
That test covers form, never whether a term was the right one for a column.
