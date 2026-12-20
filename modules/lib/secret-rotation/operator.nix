{ lib, ... }:
let
  # The recipient age-plugin-yubikey recorded in the committed stub of the
  # YubiKey with this serial (modules/home/security/root-key/).
  stubRecipient =
    serial:
    let
      found = lib.concatMap (
        line:
        let
          m = builtins.match "#[[:space:]]+Recipient: (age1tagpq1[0-9a-z]+)" line;
        in
        lib.optional (m != null) (lib.head m)
      ) (lib.splitString "\n" (builtins.readFile ../../home/security/root-key/${serial}.txt));
    in
    if lib.length found == 1 then
      lib.head found
    else
      throw "root-key/${serial}.txt: expected one Recipient line";
  rootKey = serial: place: {
    recipient = stubRecipient serial;
    type = "mlkem768-p256-tag";
    custody = [ "hardware" ];
    holder = "cameron";
    clanUsers = [ "root" ];
    roles = [ "root" ];
    description = "PIV slot 1 of YubiKey ${serial}, kept at ${place}, with PIN policy once and touch policy always; the key releases its post-quantum seed only with its PIN. The clan user root holds both root keys.";
  };
in
{
  # The retired `&dev` anchor of .sops.yaml, from sops-dev-ssh in Bitwarden.
  flake.secretRotation.destroyedReaders = [
    "age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy"
  ];

  # One entry per recipient: an anchor and the clan users sharing its
  # recipient (cameron and crs58 for admin-user) are one key. The NixOS host
  # anchors are the machine keys of modules/lib/secret-rotation/machines.nix.
  flake.secretRotation.readerKeys = {
    ci = {
      recipient = "age1ldx73kk4kvl3mycjdhngxrrv69wn7cvhreqwzl0gphuftnj5pulqaprgel";
      type = "x25519-from-ssh";
      custody = [ "password-manager" ];
      holder = "GitHub Actions";
      roles = [ "ci" ];
      description = "Derived from the Bitwarden SSH key sops-ci-ssh; the identity is also the GitHub Actions secret SOPS_AGE_KEY, a custody the list does not name.";
    };
    admin = {
      recipient = "age1vy7wsnf8eg5229evq3ywup285jzk9cntsx5hhddjtwsjh0kf4c6s9fmalv";
      type = "x25519";
      custody = [ "offline" ];
      holder = "cameron";
      roles = [ "recovery" ];
      description = "Kept offline and not in Bitwarden.";
    };
    admin-user = {
      recipient = "age1vn8fpkmkzkjttcuc3prq3jrp7t5fsrdqey74ydu5p88keqmcupvs8jtmv8";
      type = "x25519-from-ssh";
      custody = [
        "file"
        "password-manager"
      ];
      holder = "cameron";
      clanUsers = [
        "cameron"
        "crs58"
      ];
      roles = [
        "root"
        "home"
      ];
      description = "Derived from the Bitwarden SSH key sops-admin-user-ssh; the identity is ~/.config/sops/age/keys.txt on the Macs and secrets/bridge/crs58-age-key.enc, installed on the NixOS hosts that bridge it. The clan users cameron and crs58 name the same recipient.";
    };
    root-stibnite-32720546 = rootKey "32720546" "stibnite";
    root-pyrite-32720759 = rootKey "32720759" "pyrite";
    recovery = {
      recipient = "age1pq1a99qsheshswvvpd5jetsdty94lr2sz9gvm0e32dlspfpg9jfs7y5vwrf9gw9e2zkj2hgpqr5wnd8w7u4pdnm2te7adxf5v30d9xqe3aq0us4wqvxzd6xp5nm8tynx8ljngaqegjnhyax9fywv9e8qvt3rag4zqg3e2m7d7dd8322vn2kzhwksxvzxph039aqz5e4zl6c5qed26mp3d39ufam7pcsmz9xcd8u42gquvdwtpajw0zkxudmjlag5eellgl93zju65zzyklh9e7hd237yu26ufsklcdrrlpk9sg3r3w6tjwx5gpev5q36asm3yp9ka53gkcs0ca8afpjrpkm9lhfzzlr73sgxp608sd29gfnqpgykl4zsqawa7r05fmcytc95efxgk2dkazvf6ewfterj5qnt5rfcgvzyuw2jp9kem26lnvkvy3f995ejjwdeus4shxydarupw4tddfcwyzm0epcyl4nazxtwlv0setal3ncfwxqvvcscypn4usygt6ls3g0kjx0ycxrjchmdr5nv4ev4z2dnx3nvxyzc2tgq077sdkxugm6zznxensjn7yxn7kgrtx3ccujvaq40jdq8z3ukrwp2uk37au6xtpya2zvqacfxsvnzy3kr8rr07z8ypxtjaqpvtujg4479vl4w7wvevxfdhh6g4wfkemhufslja44g3z9hav3x3m2q8gs5dah89da2d2gp5vgk2fl504fszstzsjss6mntvdxwy7jk5sxxrqysu5ejwmtz6y332mq9wm2hvc95fw8c6wpkjggveyndzvdzjsxzqtt6en5hner44ffrypucyf9cwyvhgsc8m42tgjqvyzmhvpst756pvds5qh8fraxgpxz7z8m5zvsmxrkrf5y3ysx5nu9s2trqqkzz9zzr4ay0nkupvemfqknncvrg33hme9rkmfvga40sq8qxcqehptuyn94wkuuy9fp93a3pu9gqy42s0pvc9m2cy5zvjtqjpyd7pn3jrwzjt45f93x0z3hju4rc9ts78zzk3s3npxw435v2ag22rjp45g9zv4yyaa6xuujj6rwwzxydtde5dn8gmel7uj3gguzjqxfg0v2ywfq2km3x6qs4mr8zy7rh0z94pjldwklscut2c4a9wqttnjp4kjwgeudqzscwspsl9ysdv5rx7emsq3ngq0nwwthsjgu8edv3r94ew436qtqdpvlchqnyq9u43uuh2wx2yctlkyp9xq9nz5pcz7w2aazspvl0gzf9cz2xmyg5evt5krdn3gwvnpe49kf9f0m0a6rgcq05w476gkw6e4p5wv2dyvxttkxcw9ww6f5u3r4htvvwqa8xndchdew8ezpajwtxaa5pc5ydjwqjkynfjjtr54srmw8wtcgtwdl9wux3xx9uvymtpcq0nyjwe38mvjf2cpdrae5q4hezs908wna2sge356zax52sa04xj0cvn3xnzzqvj289kvyq5qhe268vlrd2w9jc6ck7tyrjlmj0ap957g02a6r3vj0ec6eaasgenljhnkts4u0sensl2z3cma5shd7y9nfg54hvgg7l87g32ycs9vlnw3w9dq5c0pfrznqhzmu93w9she32wdsef93cyexmpmn9azm2vxpcqqyszg4udjksh7ez63lrtm6ju3lemp0lx3s2c4qnkeg2acjuxek089ux05tcevsj2pj882ncc8lkgyf4v6cpwveee5jdwnzdxp3vkdcafzxjfgueztphy4zyvunspymy4j563ctzffygk9za0yvv69jtn9zp2e3xn79s85ukk0da3gufjtxzutm5pmywe0yrtrk24vzxyq8w7nre2gakfzm0fzrtflgwzfyay2uweagcre2tczqzraswhll6na56xns7rh5766fh3rxe5em430q20psmtxldaqzn69qxytyzlyz";
      type = "mlkem768-x25519";
      custody = [ "password-manager" ];
      holder = "crs58";
      clanUsers = [ "recovery" ];
      roles = [ "recovery" ];
      description = "An item in crs58's Bitwarden vault, held wherever the vault is synced and unlocked: on Bitwarden's servers in encrypted form and on every device logged in to the vault, phones included. It reads every encrypted file in both trees with no touch and no hardware, so the vault alone opens every value, also after the classical readers are retired. It replaces admin as the recovery key. The clan user recovery holds it and is a member of the sops group custodians.";
    };
    crs58-home-stibnite = {
      recipient = "age1pq1e25zwn4rrytcwnmjnyps44jglzzgyut39j2vvjemascwjjck437gpckgzcckjphrwc4q0yy6tqaeyg0kwxqmdje9dzw4q2qa285csu742wlyqng25swlswgrrdrv4zthzxsvyw0sze9n3jcaqrsrra2vev6uw88pazamvacywjrfxh7rsfxf383kv0r2a24k2takfk0fc7g50p2lnq4lqgmvqnkzk5mm9pn3ngqhj48m8s55kydyw876jndje9c26cqefrx24dprwsfhz02p3fmpye3276du989j94y9r5v4tntctf5rykgu424kaqqywpe4ejhjyelaf4tz9v38amtek7kackpnwd59pjkxz62qrwmy0cfhdy9e6z88ff50w7tkccwf4hfztgcd4sjgcxzgcpe957d9924lnfyjfft4uzml305cgn6v0lhyjzzzcgv0hkfkkx5ygz0n8w92wfpesjqeruzddfu3f4kz2hhvw07ym3udhxjzqt4sye4pwzg8c72mughlxecr99jhx4hre8a7v6lj8vsha5tzve9jx254njt3w3xsxvalnkzk3m7vzs2qgwsghg340jcltfek9gy97xtttjeg89su5jt9a5jajlyrcjftysuzvwqwqdagc7p0y6evcawfge7t5sx0fxwpldnx7dvvej68duwj4qml7ymn4x927dmge793wmm9032c7p6a4uazyscn6asjvkxavcglgpqxw3v49042fs9uduyyk2mg6ae76hpamxp52dh6w46a3t7a5crd8sp42a9ghujm0pfms7t6wccek5zgdqmg4fj93typgj0mjjqxl3m6j6y6usemz6p9vxdm4sfs2ashpmnyjjsndxm7jtc4lj8y8s9ntzutwve4sm3pxqtedz34gpsf3pcmnhsvdd8ukx88wsaygv2laf3s7fgj5ky2ds0dhvx4egu2tjref7gypaleklvxpdf8vqfppts3zvpjvevp9xx7ts67n63w6dd5yxvvxmmvq2unlsg4cwz6mh4x4j8986a9jufzlddfp5jk623xaq3hj5nswukkgqn2wvr3yd2gqqlrxqj3kyt0ca296yveerqju4ven6vks0mjjqlethr46qm45n5zd69wqv4w3qtdz96s9ytn0us2gr29hx5cgqz86dx9gtkrwt8hesjchvr3y8zr9ssge8q52s0nvequwj67qp584w4x4u7ye8pn9qzcfged4swus6pqsat9jzuu9c5renpgkpj0uw9htffg5es3zmnhnzf4t3ap4vn6la4sc4lcpvv30dgxql9kkpd87pj30gnsxdld5fymaf3pzgvlupuhr5m5humu8gyf26g9wfmp09vy4t4s5nwavgrmfjzh5c9kpv3z4lp3rvmjrvkjrxrwmqky0na6smeeh97kwctn6jpvykxpgh5nm78swdyq8ppk0zlq4s4khwat3aaxn7vdeze76j28vjtnna9x4tqre5a0t93thg69ev9gh74e66lqshyxn2frrpa7azqdg84r0fav8u2fwu7k54z0mexgun6mkux9en0gfd5pmvwwy9nzqukxqpmxrc5dfrauc5mxvyruf6fj0tu9kex7kjvnwfh9j2ny6mauy5g4k7xd2qfj767ce5fxa96sx3m384w056evq58fsv6vl8yxcxnfrj53jmewyggrv89nfu6mvv3k58yzejtay25fxdvtrxny2hxhx2mvhz25yzuhac6dhrw2aqnr0vuw2yls6c4mxrpq5upxc2ffqv5vfyzqcjzngdwzflfk3lav4m0g9vlc2qgu6mr72mm488xmfzkyyqwvcghwh2ha9zef7xz7p3ukrnnwmq26x8kld746x2322x2g323mza6xj7w7v2k9ct4007np6c4ylk6anrl8gz7d0d90a0hja4c9junsjvkcwvs3jq9c";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "crs58";
      clanUsers = [ "crs58-home-stibnite" ];
      roles = [
        "home"
        "deployer"
      ];
      # A deploy of stibnite decrypts only its stored machine key: every
      # stibnite var is needed for services, so the host decrypts those itself.
      reads = [
        "secrets/home-manager/users/crs58/secrets.yaml"
        "sops/secrets/stibnite-age.key/secret"
      ];
      description = "~/.config/sops/age/home.txt of crs58 on stibnite. Its deployer role is for stibnite only, which deploys itself from that account; the clan user crs58-home-stibnite is linked only from stibnite's machine key.";
    };
    raquel-user = {
      recipient = "age12w0rmmskrds6m334w7qrcmpms5lpe3llah6wf8ry5jtatvuxku2sarl8ut";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "raquel";
      clanUsers = [ "raquel" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from the SSH key the .sops.yaml anchor names sops-raquel-user-ssh. The clan user raquel names the same recipient.";
    };
    janettesmith-user = {
      recipient = "age1mqfqckczkulpne7265j5cxn0pspdlxd3d0kav368u2c2fwknnc4qe27dec";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "janettesmith";
      clanUsers = [ "janettesmith" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from an SSH key. The clan user janettesmith names the same recipient.";
    };
    christophersmith-user = {
      recipient = "age1xz7gmqx7m0pn8u2nq8x05efq6dj52ym6c9gat5xj4am6x9sauq6sfzd2fn";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "christophersmith";
      clanUsers = [ "christophersmith" ];
      roles = [ "home" ];
      description = "Derived by ssh-to-age from an SSH key. The clan user christophersmith names the same recipient.";
    };
    tara-user = {
      recipient = "age1krkf4ht5r2uufp0qkj6eu7pj9j04n7lz0tjlazmqzc3lhnjqt99sam42yp";
      type = "x25519-from-ssh";
      custody = [
        "file"
        "password-manager"
      ];
      holder = "tara";
      roles = [ "home" ];
      description = "Derived from the Bitwarden SSH key sops-tara-user-ssh; the identity is secrets/bridge/tara-age-key.enc, installed on the NixOS hosts that bridge it.";
    };
    claude-sandbox-user = {
      recipient = "age1sfddwr9waenu8du9mpxj7l4cfz7w3pkng4tc6xk4k4z09wj9tu8smr9xcf";
      type = "x25519-from-ssh";
      custody = [ "password-manager" ];
      holder = "claude-sandbox";
      roles = [ "home" ];
      description = "Derived from the Bitwarden SSH key sops-claude-sandbox; the identity is also the SOPS_AGE_KEY variable of the Claude Code cloud environment, a custody the list does not name.";
    };
    runner-user = {
      recipient = "age1e4stxh6x4xzvyjhc5rg3vj2e4u5696mu0szccaxeg5hnuw65duvstap9n8";
      type = "x25519-from-ssh";
      custody = [ "unrecorded" ];
      holder = "runner";
      roles = [ "home" ];
      description = "Derived by ssh-to-age from the SSH key the .sops.yaml anchor names sops-runner-user-ssh.";
    };
  };

  flake.secretRotation.secrets =
    let
      shared = "legacy:secrets/shared.yaml";
      argocd = "legacy:secrets/clusters/local/argocd-repo-credentials.enc.yaml#spec/secretTemplates/0";
      stepCaKeys = "legacy:secrets/clusters/local/step-ca-keys.enc.yaml";
      stepCaSecret = "legacy:secrets/clusters/local/step-ca-sopssecret.enc.yaml#spec/secretTemplates";
      issued = place: class: {
        origin = "issued";
        inherit place class;
        procedure = "reissue-legacy";
      };
      identifier = place: {
        origin = "issued";
        inherit place;
        class = "identifier";
      };
      fixture = {
        origin = "generated";
        class = "fixture";
      };
      caKey = key: {
        origin = "generated";
        place = "k3d";
        procedure = "ca-overlap";
        class = "ca-key";
        mirrors = [ "${stepCaSecret}/1/stringData/${key}" ];
      };
      caKeyCopy = key: {
        origin = "generated";
        place = "k3d";
        procedure = "ca-overlap";
        class = "ca-key";
        mirrors = [ "${stepCaKeys}#${key}" ];
      };
      reader = place: name: {
        select = "The private half of the reader key ${name}";
        origin = "imported";
        inherit place;
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ name ];
      };
      darwinHostKey = host: {
        select = "The SSH host key of ${host}, generated by macOS and pinned in the fleet's known hosts";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "host-identity";
      };
    in
    {
      "${shared}#CACHIX_AUTH_TOKEN" = issued "cachix" "third-party-key" // {
        mirrors = [ "outside:actions-CACHIX_AUTH_TOKEN" ];
      };
      "${shared}#CACHIX_CACHE_NAME" = identifier "cachix";
      "${shared}#GITHUB_TOKEN" = issued "github-cameron" "forge-token";
      "${shared}#BITWARDEN_EMAIL" = identifier "keystore";
      "${shared}#CLOUDFLARE_API_TOKEN" = issued "cloudflare" "cloud-admin" // {
        overlap = true;
      };
      "${shared}#CLOUDFLARE_ACCOUNT_ID" = identifier "cloudflare";
      "${shared}#FAST_FORWARD_PAT" = issued "github-cameron" "forge-token" // {
        mirrors = [ "outside:actions-FAST_FORWARD_PAT" ];
      };
      "${shared}#FLAKE_UPDATER_APP_ID" = identifier "github-cameron";
      "${shared}#FLAKE_UPDATER_PRIVATE_KEY" = issued "github-cameron" "app-key" // {
        overlap = true;
        mirrors = [ "vars:vanixiets-effects-secrets/flake-updater-private-key" ];
      };

      "legacy:secrets/bridge/crs58-age-key.enc#data" = {
        origin = "imported";
        place = "keystore";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "admin-user" ];
        mirrors = [ "outside:reader-admin-user" ];
      };
      "legacy:secrets/bridge/tara-age-key.enc#data" = {
        origin = "imported";
        place = "keystore";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "tara-user" ];
        mirrors = [ "outside:reader-tara-user" ];
      };

      "${argocd}/name" = identifier "k3d";
      # The one label's key contains `/`, so the mapping is entered whole.
      "${argocd}/labels" = identifier "k3d";
      "${argocd}/type" = identifier "k3d";
      "${argocd}/stringData/type" = identifier "k3d";
      "${argocd}/stringData/url" = identifier "k3d";
      "${argocd}/stringData/username" = identifier "k3d";
      "${argocd}/stringData/password" = issued "github-cameron" "forge-token";

      "${stepCaKeys}#root_ca_key" = caKey "root_ca_key";
      "${stepCaKeys}#intermediate_ca_key" = caKey "intermediate_ca_key";
      "${stepCaSecret}/0/name" = identifier "k3d";
      "${stepCaSecret}/0/type" = identifier "k3d";
      "${stepCaSecret}/1/name" = identifier "k3d";
      "${stepCaSecret}/1/type" = identifier "k3d";
      "${stepCaSecret}/1/stringData/root_ca_key" = caKeyCopy "root_ca_key";
      "${stepCaSecret}/1/stringData/intermediate_ca_key" = caKeyCopy "intermediate_ca_key";

      "legacy:secrets/test.yaml#test_key" = fixture;
      "legacy:secrets/test.yaml#another_key" = fixture;

      "outside:actions-CACHIX_AUTH_TOKEN" = {
        select = "GitHub Actions secret CACHIX_AUTH_TOKEN of this repository";
        origin = "issued";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "third-party-key";
        mirrors = [ "${shared}#CACHIX_AUTH_TOKEN" ];
      };
      "outside:actions-FAST_FORWARD_PAT" = {
        select = "GitHub Actions secret FAST_FORWARD_PAT of this repository";
        origin = "issued";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "forge-token";
        mirrors = [ "${shared}#FAST_FORWARD_PAT" ];
      };
      "outside:actions-SOPS_AGE_KEY" = {
        select = "GitHub Actions secret SOPS_AGE_KEY of this repository: the ci reader's identity";
        origin = "imported";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "recipient-key";
        unlocks = [ "ci" ];
        mirrors = [ "outside:reader-ci" ];
      };
      "outside:cloud-environment-SOPS_AGE_KEY" = {
        select = "SOPS_AGE_KEY variable of the Claude Code cloud environment: the claude-sandbox-user identity";
        origin = "imported";
        place = "claude-cloud";
        procedure = "unrecorded";
        class = "recipient-key";
        unlocks = [ "claude-sandbox-user" ];
        mirrors = [ "outside:reader-claude-sandbox-user" ];
      };

      "outside:reader-ci" = reader "keystore" "ci" // {
        mirrors = [ "outside:actions-SOPS_AGE_KEY" ];
      };
      "outside:reader-admin" = reader "offline" "admin";
      "outside:reader-admin-user" = reader "keystore" "admin-user" // {
        mirrors = [ "legacy:secrets/bridge/crs58-age-key.enc#data" ];
      };
      "outside:reader-root-stibnite-32720546" = reader "yubikey" "root-stibnite-32720546";
      "outside:reader-root-pyrite-32720759" = reader "yubikey" "root-pyrite-32720759";
      "outside:reader-recovery" = reader "keystore" "recovery" // {
        select = "The recovery key's identity, an item in crs58's Bitwarden vault, on Bitwarden's servers and every device logged in to the vault";
      };
      "outside:reader-crs58-home-stibnite" = reader "workstation" "crs58-home-stibnite";
      "outside:reader-tara-user" = reader "keystore" "tara-user" // {
        mirrors = [ "legacy:secrets/bridge/tara-age-key.enc#data" ];
      };
      "outside:reader-claude-sandbox-user" = reader "keystore" "claude-sandbox-user" // {
        mirrors = [ "outside:cloud-environment-SOPS_AGE_KEY" ];
      };
      "outside:reader-raquel-user" = reader "unrecorded" "raquel-user";
      "outside:reader-janettesmith-user" = reader "unrecorded" "janettesmith-user";
      "outside:reader-christophersmith-user" = reader "unrecorded" "christophersmith-user";
      "outside:reader-runner-user" = reader "unrecorded" "runner-user";
      "outside:reader-fleet-deployer" = {
        select = "The fleet deployer's age identity, generated on cinnabar";
        origin = "generated";
        place = "host-local";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "fleet-deployer" ];
      };

      "outside:emergency-root-key" = {
        select = "crs58's login key (loginKeys.current, the RSA key the vault offers as ~/.ssh/bitwarden-login.pub), authorized for root on every NixOS machine. The earlier Ed25519 login key, sops-admin-user-ssh in the vault, is authorized for login on no host and at no service: gitea's copy was deleted, and GitHub lists it neither among the account's authentication keys nor among its signing keys. It stays in the vault, not destroyed, as the source of the admin-user reader (outside:reader-admin-user) until the operator stops being a secrets reader; the vault is not its only copy";
        origin = "imported";
        place = "keystore";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:terraform-deploy-key" = {
        select = "terraform/.terraform-deploy-key, the SSH key OpenTofu installs on new Hetzner machines";
        origin = "generated";
        place = "terraform";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:gcp-terraform-deploy-key" = {
        select = "terraform/.gcp-terraform-deploy-key, the SSH key OpenTofu installs on new GCP machines";
        origin = "generated";
        place = "terraform";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:zerotier-metrics-token" = {
        select = "ZeroTier's metricstoken.secret, generated on each host that runs ZeroTier";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "service-shared";
      };

      "outside:ssh-host-key-stibnite" = darwinHostKey "stibnite";
      "outside:ssh-host-key-rosegold" = darwinHostKey "rosegold";
      "outside:ssh-host-key-argentum" = darwinHostKey "argentum";
      # The Mac that held the name blackphos was erased; the vault item
      # sops-blackphos-ssh still holds its host key, and ssh-to-age of that
      # key is the retired `&blackphos` reader. It unlocks no reader today,
      # but it opens every revision that reader could read: secrets/shared.yaml
      # and secrets/test.yaml until the narrowing that retired `&dev`, the two
      # step-ca files of secrets/clusters/local/ until their re-encryption for
      # `&ci`, and earlier files since removed. Those values stay due as held
      # by a removed reader that is not destroyed. Once the item is deleted,
      # this entry goes and the reader key joins destroyedReaders.
      "outside:ssh-host-key-blackphos" = darwinHostKey "blackphos" // {
        select = "The SSH host key of the Mac that held the name blackphos, erased with that Mac and kept only as the Bitwarden item sops-blackphos-ssh; it unlocks no current reader but opens every revision the retired &blackphos reader could read";
        origin = "imported";
        place = "keystore";
      };
    };
}
