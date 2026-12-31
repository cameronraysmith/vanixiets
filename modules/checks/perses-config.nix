# perses-config - the serving configuration is judged by one predicate.
#
# flake.lib.persesServingFailures (modules/nixos/perses.nix) is asserted over
# magnetite's own values in the module. This check judges the predicate
# itself without evaluating a NixOS configuration: a literal valid input,
# written here independently of the module but for the names of the renamed
# views (flake.lib.persesMovedViews), must pass, and at least one
# mutant per clause of design D10 must fail. Each mutant's name carries the
# clause number it targets, and the check requires the first failure it
# reports to be that clause's, so a mutant rejected for another reason does
# not count for its clause.
#
# It also holds the host-deployments view, a committed text, to
# flake.lib.fleetConvergence. Each VALUES list in a query names the servers
# that take releases and says which are laptops. The description of the panel
# "Servers" names the other hosts. Each mutant plan must be refused, and so
# must the view with another list in one panel or in a panel added to it.
{ config, lib, ... }:
let
  credsDir = "/run/credentials/perses.service";
  allowHeaders = [
    "Accept"
    "Accept-Encoding"
    "Content-Type"
    "Content-Length"
    "User-Agent"
    "x-greptime-db-name"
  ];
  movedViews = config.flake.lib.persesMovedViews;
  view = name: {
    kind = "Dashboard";
    metadata = {
      inherit name;
      project = "fleet";
    };
  };
  valid = {
    listenAddress = "127.0.0.1";
    port = 8095;
    settings = {
      security = {
        enable_auth = true;
        readonly = true;
        cookie.secure = true;
        encryption_key_file = "${credsDir}/encryption-key";
        secret_file_allowed_directories = [ credsDir ];
        authentication = {
          disable_sign_up = true;
          refresh_token_ttl = "465m";
          access_token_ttl = "15m";
          providers = {
            enable_native = false;
            oidc = [
              {
                slug_id = "kanidm";
                name = "Kanidm";
                client_id = "perses";
                client_secret_file = "${credsDir}/kanidm-client-secret";
                issuer = "https://accounts.scientistexperience.net/oauth2/openid/perses";
                redirect_uri = "https://obs.scientistexperience.net/api/auth/providers/oidc/kanidm/callback";
                scopes = [
                  "openid"
                  "profile"
                  "email"
                ];
              }
            ];
          };
        };
        authorization.provider.native.guest_permissions = [
          {
            actions = [ "read" ];
            scopes = [
              "Dashboard"
              "Project"
              "Folder"
              "GlobalDatasource"
              "Datasource"
              "Variable"
              "GlobalVariable"
            ];
          }
        ];
      };
      datasource.proxy.allowed_networks = [ "127.0.0.0/8" ];
      plugin.path = "/var/lib/perses/plugins";
      database.file.folder = "/var/lib/perses/db";
    };
    unit = {
      serviceConfig = {
        LoadCredential = [
          "kanidm-client-secret:/run/secrets/k"
          "encryption-key:/run/secrets/e"
          "perses-password:/run/secrets/p"
        ];
        MemoryHigh = "192M";
        MemoryMax = "256M";
      };
      preStart = "rm -rf /var/lib/perses/plugins && if [ -d /var/lib/perses/db ]; then find /var/lib/perses/db -mindepth 1 -maxdepth 1 ! -name users -exec rm -rf {} +; fi\n";
    };
    vhost = {
      forceSSL = true;
      enableACME = true;
      locations = {
        "/" = {
          proxyPass = "http://127.0.0.1:8095";
          extraConfig = ''proxy_set_header x-greptime-auth "";'';
        };
        "= /metrics" = {
          return = "404";
        };
      }
      // lib.mapAttrs' (
        old: new:
        lib.nameValuePair "= /projects/fleet/dashboards/${old}" {
          return = "301 /projects/fleet/dashboards/${new}$is_args$args";
        }
      ) movedViews;
    };
    client = {
      originUrl = "https://obs.scientistexperience.net/api/auth/providers/oidc/kanidm/callback";
      scopeMaps.perses_users = [
        "openid"
        "profile"
        "email"
      ];
    };
    resources = [
      {
        kind = "GlobalSecret";
        metadata.name = "greptimedb-perses";
        spec.basicAuth = {
          username = "perses";
          passwordFile = "${credsDir}/perses-password";
        };
      }
      {
        kind = "GlobalDatasource";
        metadata.name = "greptimedb-promql";
        spec.plugin.spec.proxy.spec = {
          url = "http://127.0.0.1:4000/v1/prometheus";
          secret = "greptimedb-perses";
          headers."x-greptime-db-name" = "fleet";
          inherit allowHeaders;
          allowedEndpoints = [
            {
              method = "POST";
              endpointPattern = "^/api/v1/(query|query_range|labels|series)$";
            }
          ];
        };
      }
    ]
    ++ map view (lib.unique (lib.attrValues movedViews));
  };
  set = path: value: lib.recursiveUpdate valid (lib.setAttrByPath path value);
  mapProvider =
    f:
    set [ "settings" "security" "authentication" "providers" "oidc" ] (
      map f valid.settings.security.authentication.providers.oidc
    );
  mapResource =
    kind: f:
    valid
    // {
      resources = map (r: if r.kind == kind then f r else r) valid.resources;
    };
  mapDsSpec =
    f:
    mapResource "GlobalDatasource" (
      r: lib.recursiveUpdate r { spec.plugin.spec.proxy.spec = f r.spec.plugin.spec.proxy.spec; }
    );
  # Keyed "<clause>-<name>"; the clause is design D10's number.
  mutants = {
    "1-listenAll" = set [ "listenAddress" ] "";
    "1-port8080" = set [ "port" ] 8080;
    "2-notReadonly" = set [ "settings" "security" "readonly" ] false;
    "2-noAuth" = set [ "settings" "security" "enable_auth" ] false;
    "2-insecureCookie" = set [ "settings" "security" "cookie" "secure" ] false;
    "2-nativeLogin" = set [ "settings" "security" "authentication" "providers" "enable_native" ] true;
    "2-signUp" = set [ "settings" "security" "authentication" "disable_sign_up" ] false;
    "2-longRefresh" = set [ "settings" "security" "authentication" "refresh_token_ttl" ] "24h";
    "2-longAccess" = set [ "settings" "security" "authentication" "access_token_ttl" ] "16m";
    "2-unparsedTtl" = set [ "settings" "security" "authentication" "access_token_ttl" ] "15 minutes";
    "3-noProvider" = set [ "settings" "security" "authentication" "providers" "oidc" ] [ ];
    "3-pkceOff" = mapProvider (p: p // { disable_pkce = true; });
    "3-otherIssuer" = mapProvider (
      p: p // { issuer = "https://accounts.scientistexperience.net/oauth2/openid/omnigent"; }
    );
    "3-redirectElsewhere" = set [ "client" "originUrl" ] "https://omni.scientistexperience.net/cb";
    "4-keyOutside" = set [ "settings" "security" "encryption_key_file" ] "/var/lib/perses/key";
    "4-secretOutside" = mapProvider (p: p // { client_secret_file = "/etc/perses/client-secret"; });
    "4-passwordOutside" = mapResource "GlobalSecret" (
      r: lib.recursiveUpdate r { spec.basicAuth.passwordFile = "/nix/store/x-perses-password"; }
    );
    "4-secondAllowedDir" =
      set
        [ "settings" "security" "secret_file_allowed_directories" ]
        [
          credsDir
          "/etc"
        ];
    "4-notLoaded" =
      set
        [ "unit" "serviceConfig" "LoadCredential" ]
        [
          "kanidm-client-secret:/run/secrets/k"
          "perses-password:/run/secrets/p"
        ];
    "5-anyNetwork" = set [ "settings" "datasource" "proxy" "allowed_networks" ] [ "0.0.0.0/0" ];
    "6-guestWrites" =
      set
        [ "settings" "security" "authorization" "provider" "native" "guest_permissions" ]
        [
          {
            actions = [ "*" ];
            scopes = [ "Dashboard" ];
          }
        ];
    "7-unanchored" = mapDsSpec (_: {
      allowedEndpoints = [
        {
          method = "POST";
          endpointPattern = "/api/v1/query";
        }
      ];
    });
    "7-unanchoredEnd" = mapDsSpec (_: {
      allowedEndpoints = [
        {
          method = "POST";
          endpointPattern = "^/api/v1/query";
        }
      ];
    });
    "7-deleteMethod" = mapDsSpec (_: {
      allowedEndpoints = [
        {
          method = "DELETE";
          endpointPattern = "^/api/v1/series$";
        }
      ];
    });
    # Perses forwards every path of a datasource that lists no endpoints.
    "7-noEndpoints" = mapDsSpec (_: {
      allowedEndpoints = [ ];
    });
    "7-otherDatabase" = mapDsSpec (_: {
      headers."x-greptime-db-name" = "devloop";
    });
    "7-otherSecret" = mapDsSpec (_: {
      secret = "greptimedb-admin";
    });
    "7-storeElsewhere" = mapDsSpec (_: {
      url = "http://127.0.0.1:4006/v1/prometheus";
    });
    "7-portPrefix" = mapDsSpec (_: {
      url = "http://127.0.0.1:40001/v1/prometheus";
    });
    "7-noAllowHeaders" = mapResource "GlobalDatasource" (
      r: lib.recursiveUpdate r { spec.plugin.spec.proxy.spec.allowHeaders = null; }
    );
    "7-authAllowed" = mapDsSpec (_: {
      allowHeaders = allowHeaders ++ [ "x-greptime-auth" ];
    });
    "8-literalPassword" = mapResource "GlobalSecret" (
      r: lib.recursiveUpdate r { spec.basicAuth.password = "x"; }
    );
    "8-projectDatasource" = valid // {
      resources = valid.resources ++ [
        {
          kind = "Datasource";
          metadata = {
            name = "open";
            project = "fleet";
          };
          spec = { };
        }
      ];
    };
    "8-projectSecret" = valid // {
      resources = valid.resources ++ [
        {
          kind = "Secret";
          metadata = {
            name = "s";
            project = "fleet";
          };
          spec = { };
        }
      ];
    };
    "9-noTls" = set [ "vhost" "forceSSL" ] false;
    "9-noAcme" = set [ "vhost" "enableACME" ] false;
    "9-noStrip" = set [ "vhost" "locations" "/" "extraConfig" ] "";
    "9-otherUpstream" = set [ "vhost" "locations" "/" "proxyPass" ] "http://127.0.0.1:4000";
    "9-metricsOpen" = valid // {
      vhost = valid.vhost // {
        locations = removeAttrs valid.vhost.locations [ "= /metrics" ];
      };
    };
    "9-metricsServed" = set [ "vhost" "locations" "= /metrics" "return" ] "200";
    "9-extraLocation" = set [ "vhost" "locations" "/dashboard/" ] {
      proxyPass = "http://127.0.0.1:4000";
    };
    "9-redirectElsewhere" = set [
      "vhost"
      "locations"
      "= /projects/fleet/dashboards/devloop"
      "return"
    ] "301 https://example.org/projects/fleet/dashboards/delivery$is_args$args";
    "9-redirectTwice" = set [
      "vhost"
      "locations"
      "= /projects/fleet/dashboards/devloop"
      "return"
    ] "301 /projects/fleet/dashboards/change-flow$is_args$args";
    "9-redirectMissing" = valid // {
      vhost = valid.vhost // {
        locations = removeAttrs valid.vhost.locations [ "= /projects/fleet/dashboards/change-flow" ];
      };
    };
    "9-redirectProxied" = set [ "vhost" "locations" "= /projects/fleet/dashboards/devloop" ] {
      proxyPass = "http://127.0.0.1:8095";
    };
    "9-redirectToNoView" = valid // {
      resources = lib.filter (r: r.metadata.name != "delivery") valid.resources;
    };
    "9-oldViewProvisioned" = valid // {
      resources = valid.resources ++ [ (view "change-flow") ];
    };
    "10-secondGroup" = set [ "client" "scopeMaps" "other_access" ] [ "openid" ];
    "11-pluginsOnTmpfs" = set [ "settings" "plugin" "path" ] "/run/perses/plugins";
    "11-noWipe" = set [ "unit" "preStart" ] "";
    "11-noPluginWipe" = set [
      "unit"
      "preStart"
    ] "find /var/lib/perses/db -mindepth 1 -maxdepth 1 ! -name users -exec rm -rf {} +\n";
    "11-usersWiped" = set [ "unit" "preStart" ] "rm -rf /var/lib/perses/db /var/lib/perses/plugins\n";
    "11-bigMemory" = set [ "unit" "serviceConfig" "MemoryMax" ] "1G";
    "11-highAtMax" = set [ "unit" "serviceConfig" "MemoryHigh" ] "256M";
  };
  clauseOf = name: lib.head (lib.splitString "-" name);
  failures = config.flake.lib.persesServingFailures;
  # The first failure a mutant draws must be its own clause's, numbered "<n>:".
  misjudged = lib.filterAttrs (
    n: m:
    let
      fs = failures m;
    in
    fs == [ ] || !(lib.any (f: lib.hasPrefix "${clauseOf n}: " f) fs)
  ) mutants;
  convergencePlan = config.flake.lib.fleetConvergence;
  deploymentsView = lib.importJSON ../nixos/perses/resources/dashboard-host-deployments.json;
  convergenceFailures =
    plan: config.flake.lib.persesConvergenceFailures (convergencePlan // plan) deploymentsView;
  convergenceAccepted = lib.filterAttrs (_: plan: convergenceFailures plan == [ ]) {
    hostDropped.enrolled = lib.tail convergencePlan.enrolled;
    observeOnlyChanged.observeOnly = [ (lib.head convergencePlan.enrolled) ];
    laptopChanged.laptops = lib.subtractLists convergencePlan.enrolled convergencePlan.laptops;
    # Only the sentence on the hosts that take no releases differs.
    hostAdded.hosts = convergencePlan.hosts ++ [ "other" ];
  };
  # The panels with a list of servers, and one more, in which another list is
  # accepted.
  listsAccepted =
    let
      inherit (deploymentsView.spec) panels;
      queryPath = [
        "spec"
        "plugin"
        "spec"
        "query"
      ];
      hasList =
        panel: lib.any (q: lib.hasInfix "VALUES" (lib.getAttrFromPath queryPath q)) panel.spec.queries;
      changed =
        panel:
        lib.recursiveUpdate panel {
          spec.queries = map (lib.updateManyAttrsByPath [
            {
              path = queryPath;
              update = lib.replaceStrings [ ") AS v" ] [ ", ('other', 4)) AS v" ];
            }
          ]) panel.spec.queries;
        };
      mutated = lib.mapAttrs (_: changed) (lib.filterAttrs (_: hasList) panels) // {
        added = changed panels.late;
      };
    in
    lib.attrNames (
      lib.filterAttrs (
        name: panel:
        config.flake.lib.persesConvergenceFailures convergencePlan (
          lib.recursiveUpdate deploymentsView { spec.panels.${name} = panel; }
        ) == [ ]
      ) mutated
    );
  # The column "Waits for" shows words for the gate's codes. A code without words
  # would stand there bare, and words for no code are left from a code that went.
  waitWords = map (cell: cell.condition.spec.value) (
    (lib.findFirst (column: column.name == "code") {
      cellSettings = [ ];
    } deploymentsView.spec.panels.servers.spec.plugin.spec.columnSettings).cellSettings
  );
  waitWordsMissing = lib.subtractLists waitWords convergencePlan.waitCodes;
  waitWordsLeft = lib.subtractLists convergencePlan.waitCodes waitWords;
  # The views' texts for other repositories name the one they are committed with
  # only beside the others, so a query that counts builds and spells its
  # condition another way is found before a switch leaves it behind.
  committedSlug = "cameronraysmith/vanixiets";
  switchedPlan = convergencePlan // {
    sourceSlug = "example/followed";
    builtBefore = [
      {
        slug = committedSlug;
        attrPrefix = "";
      }
    ];
    built = {
      slug = "example/builder";
      attrPrefix = "member-";
    };
  };
  committedOnly =
    text:
    let
      left =
        lib.replaceStrings
          [
            "'example/followed', 'example/builder', '${committedSlug}'"
            "builds of example/followed and example/builder and ${committedSlug}"
          ]
          [
            ""
            ""
          ]
          (config.flake.lib.persesViewText switchedPlan text);
    in
    lib.hasInfix committedSlug left;
  viewTexts = lib.mapAttrs (file: _: builtins.readFile (../nixos/perses/resources + "/${file}")) (
    builtins.readDir ../nixos/perses/resources
  );
  # What is wrong with the ways between the views `views`: a link or a place on
  # the home page that leads to no view, a fifth view there, which one
  # sees only by scrolling, and a view without the one tag that says what it is about.
  wayFailures =
    { views, home }:
    let
      names = map (v: v.metadata.name) views;
      address = "/projects/fleet/dashboards/";
      leadsNowhere =
        url:
        !(
          lib.hasPrefix address url
          && lib.elem (lib.head (lib.splitString "?" (lib.removePrefix address url))) names
        );
      kinds = [
        "access"
        "apps"
        "delivery"
        "operations"
      ];
    in
    lib.concatMap (
      v:
      map (l: "${v.metadata.name} links to ${l.url}, which is no view") (
        lib.filter (l: leadsNowhere l.url) (v.spec.links or [ ])
      )
      ++ lib.optional (
        lib.length (v.metadata.tags or [ ]) != 1 || !(lib.elem (lib.head v.metadata.tags) kinds)
      ) "${v.metadata.name} has not exactly one tag of ${toString kinds}"
    ) views
    ++ map (n: "the home page names ${n}, which is no view") (lib.subtractLists names home)
    ++ lib.optional (lib.length home > 4) "the home page names more than the four views its box holds";
  ways = {
    views = lib.filter (r: r.kind == "Dashboard") (map builtins.fromJSON (lib.attrValues viewTexts));
    home = config.flake.lib.persesHomeViews;
  };
  firstView = f: ways // { views = [ (f (lib.head ways.views)) ] ++ lib.tail ways.views; };
  wayMutants = {
    linkToNoView = firstView (
      v: lib.recursiveUpdate v { spec.links = [ { url = "/projects/fleet/dashboards/fleet-hosts"; } ]; }
    );
    noTag = firstView (v: v // { metadata = removeAttrs v.metadata [ "tags" ]; });
    otherTag = firstView (v: lib.recursiveUpdate v { metadata.tags = [ "metrics" ]; });
    homeNamesNoView = ways // {
      home = [ "fleet-hosts" ];
    };
    fifthOnHome = ways // {
      home = ways.home ++ [ "delivery" ];
    };
  };
  deliveryText = viewTexts."dashboard-delivery.json";
  # Two repositories share pull request numbers. So each join by number in the
  # delivery view also compares the project. So does the join of a merge to
  # the later merges, which lets its own batch in besides. Judged on the served
  # text, since the replacement of the condition above could alter it.
  joinsOf =
    text: pattern:
    lib.concatMap (
      panel:
      lib.concatMap (
        query: lib.filter lib.isList (builtins.split pattern query.spec.plugin.spec.query)
      ) panel.spec.queries
    ) (lib.attrValues (builtins.fromJSON text).spec.panels);
  joinsWithoutProject =
    text:
    let
      served = config.flake.lib.persesViewText switchedPlan text;
      byNumber = joinsOf served ''([a-z]+)[.]"pr" = ([a-z]+)[.]"pr"( AND ([a-z]+)[.]"project" = ([a-z]+)[.]"project")?'';
      byMerge = joinsOf served ''([(]l[.]"project" = p[.]"project" OR l[.]"batch" = p[.]"batch"[)] AND )?l[.]"ts" >= p[.]"landed_at"'';
    in
    assert byNumber != [ ] && byMerge != [ ];
    lib.length (
      lib.filter (m: lib.elemAt m 3 != lib.head m || lib.elemAt m 4 != lib.elemAt m 1) byNumber
    )
    + lib.length (lib.filter (m: lib.head m == null) byMerge);
  inJSON = fragment: lib.removeSuffix "\"" (lib.removePrefix "\"" (builtins.toJSON fragment));
  joinMutants =
    lib.mapAttrs (_: r: lib.replaceStrings [ (inJSON r.from) ] [ (inJSON r.to) ] deliveryText)
      {
        numberAlone = {
          from = " AND b.\"project\" = p.\"project\"";
          to = "";
        };
        anyMerge = {
          from = "(l.\"project\" = p.\"project\" OR l.\"batch\" = p.\"batch\") AND ";
          to = "";
        };
        # Served, this admits every repository the view counts.
        namedRepository = {
          from = "e.\"project\" = p.\"project\"";
          to = "e.\"project\" = '${committedSlug}'";
        };
      };
  otherSpelling = lib.replaceStrings [ "\"project\\\" = '" ] [ "\"project\\\"='" ] deliveryText;
  clausesCovered = lib.unique (map clauseOf (lib.attrNames mutants));
in
{
  perSystem =
    { pkgs, system, ... }:
    {
      # System-independent: the predicate is pure Nix, so it is emitted once.
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        perses-config.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        perses-config =
          assert lib.assertMsg (
            failures valid == [ ]
          ) "perses-config: valid input failed: ${builtins.toJSON (failures valid)}";
          assert lib.assertMsg (lib.all (m: m != valid) (
            lib.attrValues mutants
          )) "perses-config: a mutant equals valid";
          assert lib.assertMsg (
            lib.length clausesCovered == 11
          ) "perses-config: the mutants cover clauses ${builtins.toJSON clausesCovered}, not all eleven";
          assert lib.assertMsg (misjudged == { })
            "perses-config: accepted a serving mutant, or rejected it for another clause: ${
              builtins.toJSON (lib.mapAttrs (_: failures) misjudged)
            }";
          assert lib.assertMsg (convergenceFailures { } == [ ])
            "perses-config: dashboard-host-deployments.json differs from flake.lib.fleetConvergence; change it so that ${
              lib.concatStringsSep "; " (convergenceFailures { })
            }";
          assert lib.assertMsg (convergenceAccepted == { })
            "perses-config: the host-deployments view is accepted for another convergence plan: ${builtins.toJSON (lib.attrNames convergenceAccepted)}";
          assert lib.assertMsg (waitWordsMissing == [ ] && waitWordsLeft == [ ])
            "perses-config: the column \"Waits for\" of the host-deployments view has no words for ${builtins.toJSON waitWordsMissing} and words for ${builtins.toJSON waitWordsLeft}, which flake.lib.fleetConvergence.waitCodes does not hold";
          assert lib.assertMsg (listsAccepted == [ ])
            "perses-config: the host-deployments view is accepted with another list of servers in the panels ${builtins.toJSON listsAccepted}";
          assert lib.assertMsg (lib.filterAttrs (_: committedOnly) viewTexts == { })
            "perses-config: with another repository built, these views would still read the committed repository's builds alone; write the condition as \"project\" = '<slug>': ${
              builtins.toJSON (lib.attrNames (lib.filterAttrs (_: committedOnly) viewTexts))
            }";
          assert lib.assertMsg (
            otherSpelling != deliveryText && committedOnly otherSpelling
          ) "perses-config: a delivery view that a switch would leave behind is accepted";
          assert lib.assertMsg (joinsWithoutProject deliveryText == 0)
            "perses-config: ${toString (joinsWithoutProject deliveryText)} joins of the delivery view, as served for several repositories, do not compare the project";
          assert lib.assertMsg (lib.all (text: text != deliveryText && joinsWithoutProject text > 0) (
            lib.attrValues joinMutants
          )) "perses-config: a delivery view with a join that mixes repositories is accepted";
          assert lib.assertMsg (
            wayFailures ways == [ ]
          ) "perses-config: ${lib.concatStringsSep "; " (wayFailures ways)}";
          assert lib.assertMsg (lib.all (m: wayFailures m != [ ]) (
            lib.attrValues wayMutants
          )) "perses-config: views with a broken way between them are accepted";
          assert lib.assertMsg
            (
              viewTexts."dashboard-totum.json"
              == lib.replaceStrings [ "ironstar" ] [ "totum" ] viewTexts."dashboard-ironstar.json"
            )
            "perses-config: dashboard-totum.json is not dashboard-ironstar.json with totum in the place of ironstar";
          pkgs.runCommand "perses-config" { passthru = { inherit failures valid mutants; }; } ''
            ${lib.concatStrings (
              lib.mapAttrsToList (
                n: m:
                "echo ${lib.escapeShellArg "rejected: ${n}: ${lib.findFirst (f: lib.hasPrefix "${clauseOf n}: " f) "" (failures m)}"}\n"
              ) mutants
            )}
            touch $out
          '';
      };
    };
}
