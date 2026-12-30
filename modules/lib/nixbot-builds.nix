# flake.lib.nixbotBuilds: how the telemetry store names nixbot's builds of this
# flake, for every query that reads them.
#
# A convergence plan (flake.lib.fleetConvergence, or a test's) names the
# repositories: `sourceSlug`, the one the servers follow, `built`, the one
# nixbot builds, whose flake may put a prefix before this flake's check names,
# and `builtBefore`, those it built earlier. Builds of each count, under the
# names its flake gives the checks.
{ lib, ... }:
let
  # `<owner>/<repository>` and the prefix, the followed repository's first.
  repositoriesOf =
    {
      sourceSlug,
      built,
      builtBefore,
      ...
    }:
    let
      repositories = lib.unique (
        [
          {
            slug = sourceSlug;
            attrPrefix = "";
          }
          built
        ]
        ++ builtBefore
      );
    in
    assert lib.assertMsg
      (lib.all (
        r:
        builtins.match "[A-Za-z0-9._-]+/[A-Za-z0-9._-]+" r.slug != null
        && builtins.match "[a-z0-9-]*" r.attrPrefix != null
      ) repositories)
      "nixbotBuilds: a slug must be <owner>/<repository> and a prefix match [a-z0-9-]*, so no query needs an escape; got ${builtins.toJSON repositories}";
    repositories;
  slugsOf = plan: lib.unique (map (r: r.slug) (repositoriesOf plan));
  quoted = lib.concatMapStringsSep ", " (v: "'${v}'");
  # checks.<system>.<check> as the repository's flake names it.
  nameIn =
    repository: attr:
    let
      parts = builtins.match "(checks[.][^.]+[.])(.+)" attr;
    in
    assert lib.assertMsg (parts != null) "nixbotBuilds: ${attr} is no checks.<system>.<check>";
    lib.head parts + repository.attrPrefix + lib.last parts;
  inList = column: values: if values == [ ] then "false" else "${column} IN (${quoted values})";
  isOneOf =
    column: slugs:
    if lib.length slugs == 1 then "${column} = '${lib.head slugs}'" else inList column slugs;
in
{
  flake.lib.nixbotBuilds = {
    inherit repositoriesOf slugsOf nameIn;

    # The plan with one repository, both followed and built, as the committed
    # dashboards and the tests' fixture rows name it.
    onlyIn =
      slug: plan:
      plan
      // {
        sourceSlug = slug;
        built = {
          inherit slug;
          attrPrefix = "";
        };
        builtBefore = [ ];
      };

    # The condition that a row's `project` is one of the plan's.
    projectIn = plan: column: isOneOf column (slugsOf plan);

    # ci_attribute's rows of the checks in `attrs`, named as in this flake.
    # `columns` is given the expression of that name, and `where` the
    # condition on the repositories' projects, for the query's other
    # conditions. Repositories that name the checks alike are read by one
    # SELECT, since each SELECT repeats the whole list of names.
    attributeScan =
      plan:
      {
        attrs,
        columns,
        where,
      }:
      let
        repositories = repositoriesOf plan;
      in
      lib.concatMapStringsSep " UNION ALL " (
        attrPrefix:
        let
          alike = lib.filter (r: r.attrPrefix == attrPrefix) repositories;
          stored = "CAST(attr AS STRING)";
          name = if attrPrefix == "" then stored else "replace(${stored}, '.${attrPrefix}', '.')";
        in
        "SELECT ${columns name} FROM ci_attribute WHERE ${
          inList "attr" (map (nameIn { inherit attrPrefix; }) attrs)
        } AND ${where (isOneOf "project" (map (r: r.slug) alike))}"
      ) (lib.unique (map (r: r.attrPrefix) repositories));
  };
}
