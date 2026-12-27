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
  # One entry per recipient. The NixOS host anchors are the machine keys of
  # modules/lib/secret-rotation/machines.nix. No key here reads every file
  # except the root keys and the recovery key.
  flake.secretRotation.readerKeys = {
    k3d-local = {
      recipient = "age1pq1myzffmxg58up42699yrmgnryyqe6cpvn3sgsye79ctrrfwe8msxgmd4ce5x8clnwry06qyz0k695a5s9c6d3zdfr2zcwhmr928mhp8dtq4p2hdrnkq797frjpgayt0jpv9nuz9z6hsykp7q96nz3dm05pnr3jw0cyj3dy65k4saknrzyz93g2nkwz3frc3ktx6y9pgrft5m2drcmaj6lqcf85h4t4fwpw74v99tdtq7fszs0xmy4ehchpxte3xuq55x0pqcjgwse9x2n8f5a09g7nz9klwt7uz6rn4mtcn0ggm8wwztch2yhtjpkfvaj274v5rrwzqpudycvzgztuwa4gzj6dys76jyhf7urxpj8wf3ge3lwzj934nylm2cxe2guv7s6w8f7x3q4j46nqajnyhmze5wee5rjkktepdcvhjwyg6yt4vn6jdsz9jvxfyns673484aqdy5sewmz2yu85fpy9yt0ww63eq0s9t6ptqcux3kzd5zvmfm9mug28qd4jnemqqrftf99dl3tpz4krsutjwplatret22hhcup37lxdcgc50kn9qc7ewuwvjcfuchc8jprqjaq2mrudsnaza6v09e8ycg3glw9xx6c0wee4et8cw7eyzqyvafdx4rs0422v6u9q3v448l3fyl6wqng55dzg2jj9u8efaapzmv0d289ajc59q4jhd0pt6lwdx4ss39eh2665eyq7kpjfhy34nqr5d3n875sfgnxvzw6x8099ql09r8wfs6aec3ggn6ynjg5sal2mzxmcug5ac3vhr06wvee9whsy7j7spekc8ac3yy5skd8watv2wa9k45n7hyzhle9jlg42qwhkl93m4r6dnfzr4vtes0q549ufnytwe6v8dy40zern5mvws8q7py6ha709zqehnlz4kxgcs3ynxam03szv6eptv68nk4vj4mg2x39ak6t3mr6xqt62zc2gdgcny3s23sfmksckqxe3xq3nywp5kkz2epk0dmxuha4zvqaprmfk9jf9kdflfvznn08sunxcvwy63d0ev9zzst9g5fthrzzrg2k4w9hzpfagqayfkmg80fgyscpu7qhhgq6xdf8awk5p6njyvynwcdy8ucyhzmg7u3f3vvpjhdkzy9xhpj2se6ndgg35zzcyv2c4gvdgfce5n43n6vhr9zn3fzh4vv0yxjvtlqp9pvfxr7zff7uesu7v224wyd62h4psarjkv8q22gca632swfqketny2tw5m7dsk0syly4nte5hvhcrmkgdjcwdx3gpyfun93yssn5s0tmcmx23s63cqwxvu2grs0kej2he08u4wtqeysjnrtrfwd55rm4k2ea4x66jq9qjp5mz8vzz6kz50zr7u8h5w29v5sz69smr7075lg66w7sd4ahfwpjv30khtqkpwtx6s082544f7aendw5ysrxgfxdp0y4s0rfs9dm45l626mfwmyh9d923lyfzemq0y5upqseyf43pf0tsycrkls99tls948n2688njpelr9ujt9ry7ug9fmfyvlzqfnxtgu6hvxvm9srxsvgww3n2uv0p37xh452s7ck5yjg2cmrssqp63etz2qgdfshddhrssp37rx5v4gwvy9gc0lgx2vde3cwlzs43pyt5g4zn0n2d6p3wry07jk0q4zpgpcnx9jndep8yryk6e48d94wducre758zwxly0jfjy0rpudve4u8uzhenm86g2v0pzljeqagq2kfvrgqpedn9sep27m5xwrddqypqamej3zddvvthzj77kylpswgwtl8qxysdq9xsjvw2a7pl9yeynue2gm5ed6gz6dq87aeh2hkgp2f65fwlm2rv8dna3d0nhr0n7js8mrkc9k64axj4nhmjv8y6ccy8najfan3xtrhc8ll2f4vc9qgff0mfvv388cu8evl0ytptz72";
      type = "mlkem768-x25519";
      custody = [ "password-manager" ];
      holder = "GitHub Actions";
      roles = [ "ci" ];
      description = "The key the local k3d cluster's sops-secrets-operator decrypts with, in a workflow run and on a workstation alike. The identity is an item in crs58's Bitwarden vault and the GitHub Actions secret SOPS_AGE_KEY, a custody the list does not name.";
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
      roles = [ "home" ];
      # stibnite's machine key is installed with a root key
      # (`with-root-key clan vars upload stibnite --directory`), so no key
      # kept in a file on stibnite reads it.
      reads = [ "secrets/home-manager/users/crs58/secrets.yaml" ];
      description = "~/.config/sops/age/home.txt of crs58 on stibnite. It reads crs58's home secrets and nothing else: stibnite's machine key is installed with a root key, so no key kept in a file on stibnite reads it.";
    };
    crs58-home-nixos = {
      recipient = "age1pq1lyjmw8cnwf5gvtregcatgjuakavemu34yrghyle2hj0qr2uypvze794cnv9h9glc2crfm66f7kvy3eenjumhfxv5szwsu2j6zkrxnap9vdr6fz6z4q5mvwd7w9cfvm8xtjf5qzy67zts29me5vgrt26h94uwga06ayvquw5y8jfe7ntqjkyg253vxwggfgnscmgx9hnnz695xm3kuu9aeamgrza2cff83sq32lcwv5elx324en6zk8v5vluh0y6a7zvwtwtmksg26ykkwrs65yy0h3wt3ay8q56uh9tn5jxtq7u8zqwja45vszevc2xe04j3fp5a5v2rtj6tzqqpunqqzq4gc4d9vgpafq4k3rpz9fk5ktjmxep0g95m29v29qmxg2cu2d4x58v3yyk2ewfwelpsl4trt99t8ptpjd5rtkt8s8srn7j58ft35l99eju5a4plt7jfpdw58l9w8xwrax3qufr7k42ccl8f5efsnr4z6qc5ts2lp2umdjfh5l2vy3e3kkjsrg5gl3msegqss2uervdyvzj927qvv6mx9gdfhaflvc4j7grlqfcegz988qqh0q9gs3ssnf5sp9rjw6aqf6lycssy38a2vgu6nuz4fjpce7t2qhdqk3ltqlpxtecqpavkxu8md869ds4uhg55rsu6qk29gwpgp0u2fru0499d77kfqqfjnt2ygmhtpf922vc4nj3gf5m2dscrkhe5fz0q22zjxzzf88svkyr2wdemt8f2y7hu6znx7lccaqzq20zvq8ywzxx4ysyuayzpks06su0kg666gun25l9639nc95cgqsns2v45wculn8yytfqyv0ekdkgesthedqwsu5fxul5m8s983jtfx4kx3de8gw2e7qzqee7vs8frquq393ql44dj583gmz29f7e4fzgw72hqrz2vg6aq03c4dw93rplyqy3vmkz3ppn95rsjvyrt3prjgzwhdqk9284fj9x35rx3jtfzcqqfeyp2ptd49h3mcm0c2gdsj7qcvfgtcre9yvuzdj2ckuxgxaynnv3m7duz6efyqnjvps72twl8wlq22r5mgwxgt7jmxwhylxhgzvs8ggvsv3m39ac8kywgwa5utz2k4r2zxg0spru3k7tpcv6vt2kqux7pgmw3zmz60dz25e80maxy9hg53z9etzmytgy2yuldaanecv4xjx04gvxyk90hkjac6k28956qfrumelpxch5xxqlcnnqlj8qndsfxgh9yw04n8zzt79z3d62s398yxnscvx35u6q2sdqfemqv08v59uaqvvq7vxlga246c72y57u623674r4nazwe55f6g7pvkwsp8ep4wsexjk0jx3y9r3tcfreg45k2zkntwg2czactg93pds6pwguvkmmxx49eywth7ee3huxxettgvljgvaztfeyq32wtl5r5c7avkc2a334kh9r8h8z28sl53e9p9j4fupqs0z7wj25z8cxg8rtckq7rv3k48zu32p95chcmh5e3f0r3z56rvq5l2wugevd28ltkxp9m5a3qp4ydeqz3n3fhks2xdf4dc9med2k878mcd7cu03pqz57m6gy8nu28e3ymh26u9grt4yzv8j642guwptfv57qyk02gwq3zkjn7n2mzf6n9rltj3wvkgx7zgy5322gf75c5fmw85wcxszndm277gtr0t743sap3rnttyknrxzgvcuztmxshyag3nz0vguq2r9eqn5clukd3fjp6t8g8q36plj0hvf59zdvjw4cxvnygwgvj3ff302yacxmf7zqf9hgh4f6mlqg9nw3p0as5zh6sge8u5xqh4f9rv066arc95ykduzkvyggyx9emkx5kynnusc50uda4vdxu5yx8n5nv9wv7yk40dqj5yllwsu7axxgjjjx09se8yxhlaank0t0h69yy0cmsl4lg";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "crs58";
      roles = [ "home" ];
      description = "Held only as secrets/bridge/crs58-age-key.enc, which each NixOS machine decrypts with its machine key at activation and hands to crs58's home there. It was generated straight into that file, so no copy exists outside it and the machines that decrypt it.";
    };
    crs58-home-argentum = {
      recipient = "age1pq1mgtjq0g86r3fxhahcyruhjfsv3tnzdtz5puqrjas932y8p7zlwczdh5phe5jjr2gn3uuf75f4w4urec2qqd3drmsupnr8vue8gyh90pz29x8qsj5gvd39xnc5q3geerhcpkg8xv4v3x6cp606wsu7zhpe8dcpvrmjlpr83cca4fxgrzmx3nj8qyvxqqux6c7dkr8tcm4xvgvzyta6ur9p2q23jfhgd3jd0gj03rk9durw9qrwn93xw99nct5cm0uj7ps6k2299d9a7tnr8uytqqnawwj9nxr35fp7lwpy6szq06h8z4mzxvdlv4n7fws53x33t0pgj8a64gr4tmv3nw6ywzq8p9xd0ptwevu5yd9wl6g458mchha3y836zdpejspymqe2gfannejlyk6wf2qgjz4896c5nujyh52mymax4juydd4lkrmhargnju94rxf8kmptj5qjgqfh37wv90nyypy9ju83wsclc6cnsq9p0r9uppwmkpjmvf86dmxx2tvn8swyfm5tyf3uyufqt79hrg58w48f90r2argx54jnjjxswnfvh66yc94aezyr5zvl069rsf6hztscsh64u3fm4pm2ks3fjdf57mk6agz95kr2v3ymzanzd4c48ygkpg7sas09ydcd3xe9haty4udus6lxhrduzjyynxnk9h5yxz8xqwnuw2klnyz7xgpyadqj8s6kg939cuwceq4ggzndq3mk80kuuwpm62cclvepjazw4crjjpvryn989z2htrkj4tfer8a39406p92l2pcgfa5c5fzhzwgv85ewkxe5u6x4fpyyxdmz3yxge9qvurrnftaxryhu64nqkytklw7gx4r9j6024epyj64j0xsq3u6aqnlduyrunj5nt6p288pglss63rs9cv6rlaxcg9rg9c9ysfhzzaq4gpsy4yje4rewr6gxx8x7s04xqr3zg3vw40eqc578j7w5mr0k4geh6kz6dwnzpqsng54p2yj2cnjark9juur4pejyj9qnygz6wymadyfa3az2azajw5c67vqqxe0kz29n5z3nac92pleg5vqg2q5dazegx9335mgjmn3570h056fsc9ju0a82800rw0mgxargvff0xznlpnzd4u3k5hy8q2fucxzekrry4gezs95zhag8xp3retjaym5qedn9zp45smw0ry692ftqtt8hls6z6jzjc47ffanee2pu7rtn3nnrwya546u5wx2lsj02eupjc7jdgzujeh9vadv2myxq9ucf56k9fgavgl24w5a5yzafvr9z7j8d387t8ml3wxkh62yfntyy7844hedk20e6cu83zsge7rchmmmcnh4sghdnn8d6us7zh29zmfgpxktq9ae0qrg42xydvtr08xnng062gratwshnue5wyaegqprqvgzrgrnvgts96esljmxfq5gs59tn3rm5lxz63cw8cyrl6wzg8hfhgwwz7naqd27jkpj2gxfklj8rg0hk94wf3gnxsqnz69sd2en3gzsw4z9fee58l6xn7aqth26zwnkc0y5lstn85ccnx5e5sd8vere3xvjn7ftql9kaf798qayv0sznq6ew96yt9jsy0ss4kday9t9y7r8jd9ru2535hr9rxprkh92j73zvtr8fqk9kyzu28ah8y7cguvrq4uefeyewrluvh58g3ffgyp26692tdazxr4kystw09edtds232mw96pesc2fsu8lrv8z0pklkjg82gzh4qryfcc5q7fmr3zztfsl0359zjemjuht9x4mvtrnlhrkhwq3an6347jyefupy7u5w77wc7r9jvs6905qj03pvf53hrs0jftxmpd8l7n9u6hpvef6q4ntv46uhydkne8ll9av2qky7gq2sg6aph3hp2x7aas8v5hhua2agyu8j5mc8rm5e6yc0m5hl0wnvy4fmuvg";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "crs58";
      roles = [ "home" ];
      description = "Generated in the account cameron on argentum, in its ~/.config/sops/age/keys.txt, and held nowhere else.";
    };
    crs58-home-rosegold = {
      recipient = "age1pq1p7xrks0m476cxndadw6ac4f3mk9p5hu4cdyvrgj0qq5krtrl723ehp99kcpuyayzvv3lpsazu63kxzhxgjjgyqzhqv32c5pudcyaquapqgjztxvxcpzday7qy9p3tdu2gwhvjn93q59rhsnf7hzmr9wenglywpd0pxktw672ql2mvud8ym2mg6u6an9wszc0sxz679tukevx3tg8rxmtczqw4qxppgffwh524njmfnqruduluf68kc8m4r4p2up7sfy425fefrdxlslqjjt502x4dy43rgdfvfmu56s3yghnqmdw7607uq2q4hes2aa3h94ewksz5kdu4gsllvnrwnusfghddsz3qdlfhjg5s6y3lm5k583s2dmkw4g2lv2n69fqvwmqs4n6hyz9ca99wpmex83gvp9r8ugez8u30zg7hgw9gtvkj04p0qccyd7hggv4tjr9wj24qlknn9gdn9njqvhr95q5e53vqtcc5srxz5q0t3v4cytdl7dhak7848rsvcmajc9uas483gakdr8y0j0sqyqgk0p39s9474ptlmax46l4zxvutrpesmz2r2cfaxps5l749fky3d3fcwte4qpap9689xcfsv6qfzpyx8rua9cxj6g398pfyfcu6wescye64ce92etjcvrsxxfh7a3whgdc89zs9j4rjazn02d5n2exyzrunag57p3ed6h9jszet27m06auhm56g6ckpvt2c804rzpg9feffqckztg6whnycpqkcxntzv39jq6j32x2hsvfct4s29rd5rrlmlcj68pxvse8jftd23egtkrt4uener4ska2wgu54544rek5nyafg4typk9chfyfsus08jc7vezs94whj9wgvhgu2su7cqj5ajvmewdjvh9gthdmzdf9tr2kfd49upcs445tpg6h6vwtcgnzshjx2ysg6w3kmrxf9vdgaaxpgw32ts7cnzervq2qc9f3l9j3euudfls9qzy2w439mkp5alakwmhd3l8u29nw7katrmqsmzddqupky4042hy5k3f5hs5mapudpmaf6xq0yjgxlvymeh09drawrsa6qwgeu8ehw8g6duy6atmy9k8g473jnjltsglv2wal40m9uv2dt9thvee8j4xj26ce6t5ymhry6xj5nvgg35hy2dvdmd7jq9yu33umfkrjks0g6vyffqjy0wnak6q7hhhqm5cj53vj3np6m7tp87wxr37l0hzx2ejfuvsjvmj5nwx4ewedcqja5z96s5qynlfrsgfymj3y0r95455rdtesl6skf2fn8cvxugy9fr9hj842gevtcaxwsvzca4dusnfc2ray6qem8l57t5x50ccu86qg57tps43meg0cgjlvj9p0gk64rwk4yrg9h3erfjcyrwe9jdvmnhp3s4swvxdzezx4ytdpmhv9ahf2gm86k7aqrsyfqjn3g70pkm7rj7g5v929ss8aj93kktj2n56dsn5ahdh5nrt6ghg8pqs6zxqe5mg48gr4v8s3dwt4d62uug3nkekfjrxrkhlwuslu4h0q6ygznf9kr35g5rr74fqw57237pe3av75zft8xdy7z39a2t3lw45qchyuyekpyzrfxfqkeqgkzpgqtafftwzsshfzws2lugdaa9qjur67tjqlksaw2jm3u63m7uaye3q385zr62h00kvcp6cqu99std9e959vh8dmwen7vrwkmtfmdnwdnp9cj5dext9kfkhxmf3jwz7jsc9684pyc9fcjgynlceguf6av2q6yhxwagz093fl2rnzjkem4xntzvj23qujuv33cyfa2wszpa95kkapj8rxdc3hf3mf4l5qehp4g99js23nxa7wtl9p3ljsu4zpjmtkcqhwnxsuautswhz354l8x2wx9ynr3nvncyr084zppkrwv4fj964gv360rkp77gs6ltkl4";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "crs58";
      roles = [ "home" ];
      description = "Generated in the account cameron on rosegold, in its ~/.config/sops/age/keys.txt, and held nowhere else.";
    };
    raquel-home-argentum = {
      recipient = "age1pq155m9ul56r5ta8n9h0rxt67zpkf64evhsqjx2n2ztfp8s2qxvs9gyau5h0ds8t37zk66rags9zg9y00nqv38rsyf5jcvgr65grfayhuavna0y384svqlnvvf3jcwfjp2mxn5q2x757g9fppsz58e5vwhvg3255dmv7kla4cg783pxs6ahq7amc7uc2t90gwkgc35qqel62dwszwwhvsl762y62wf2ckt8zqddwh2jg697nmx2szp6lznk8hasklx8rgzlr7j8ymq6zwyxjufnz8xt6k0yh5juv2tkyrzj4ag590yssptfg9pu839y4hepr062y7pv43glrp2tep7fk6k4sd0g8v6ynvez07x03g3ys3hex3cfjmgun3pmav3j0q2vm0ct9vcnq4hxw2gstuc0ffdemvg45y8v4rleskla474egpmu7xfx0hdrjeqqlqj2ecq5k0dk86x8e3gd3p2l3nyv53ggp3jr7ddgw7rzyc639qq56zvcemc5h9yx8mwcfwu5u9y65w6sudpxp89mw69ukp944zl645kd7nrfujetp2rkkedk9yujkjsuymxyan0et80k3xwu53mz6snhpx9kngunkzmkhpy5mfwqca5pdk430ga843pzfdf42vz54wqu2jrytr7nsg5yn8npzf6ftvrn53jqqjgz9x63p0w9wvexhd37pnm3gc3se6xvjw3pnpjx89su4fqnajsv44zqsz9tuzm876sfu7262efgc2uv480zkxt9zfgdgqj6jxrc2ysch2zssnx8gyc5x4aefr7uq29nstayfzkjkpugjm2fn0wnzzfytq8cuzvdassh8rdxuae233q5r9xqyzt69mr86dgcj3dyzphydgglzvzudaedtpr2vy0yj7fl5tvn2sxakxd8s2d2vs0fhue7ylcv53l60pu4fc9n7lznz46dvruly7xzxgnudh6qxs52vr8lx7sat9htf2aee07vp984pk5ef99l9wgnujzn96f4wek30txpkcf5pnznuhxghk7ynvjnqh4v0yjaswnnzkan9ynhryyjhz2m2lmv3d75mfun8frkd0e3jw34zvfklj406qvtktn4ywzk5fdvkcsjj2jl2c4t42duam5vgp5d4n80cqfsdey204n4xsf5wamhwz25gytzc9xtpleetj3qhw7l5uslx9mu6qdpvru6xvk9d9ptvm3a6vkgkxuxxv32x3pm46ywhzkysxu72qu45yfuwcku9qhq0n39ljhan6gwe3zyn8ryv5qf6scfujxsrxtkdlpgsu69dq7xp2km7ct73cjj2wrk8n4z02sm39svhwlttcxq8dc3w8xujvm6xg5ksupntqkqd3npd7estp6uv362gafr9946p222s5guhlq5ymufaxgwc3tqnxf6svl4tz2hya9yc9tszffjxtfuplh64unz32zxyc38hdpkrz42k5drnkvcc74lvphy0ym5r26p8u9jznlk3dqju7vka5tcu55ckd9uf5vwseh9r3ezjqg04sn56w6jpadm5henlqyde9zj22zhhpa3s6l69n5mjsg0zyv0266qxarmsrz9dqmuy2eyrwq8fd4evxq2kq6q4vpa70xts749ef68y529t9wfqrxr3gv7u225d8ur2ua5nrw493yw6a9pp2p36arr3r6mwfn5epwh7zk35d3jnj3qz6l9sxg39nwknxpfhdf62nysmqd52eg3zlx4fz7x3s6qn2s2ye7c4fk4xdry69zahsz6ac5jlwnfqzq7sd4r3pdfufseczxz69csqua4smcr744esyvk9g4qs5z8zfvax2dr7j7qqrngwrzx3lvex9ag778srk7dd74favsg79gr7krhfulyj4mp5zlrt3mejtws0qrg5x4rx4yfzw8hcc2gnqqt5aqx76j0h9cy6w5dyyj67ddp";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "raquel";
      roles = [ "home" ];
      description = "Generated in raquel's account on argentum, in its ~/.config/sops/age/keys.txt, and held nowhere else.";
    };
    christophersmith-home-argentum = {
      recipient = "age1pq1rgp43z3msyy7nv2clda3d27g5rrxx4sfjfgpevm459ml7zdm44mryq6y4kuu0wugv7h8m3qqv7t2npz2p4pf3v8h62n48eat6yznau0fyavan9tczd4jcvcg08phcpw4jcmrje78c0ye9syj8wjt33vz274tw23ak2sejv37w9ujjeg5h4j8j5g03qsy6q2qz3axfdfxkly44v0u7dwd33fdmmvxprwzd6axvcl48s5ekvr7gfa9lrws96p3v3tp02y3zevgfgs9gnzs43630xtta3594ff4r4deegcpww0pj2tumt938f4m8r5ks8fjk4jyzqmlp9kvkx2ut6qkxvgedm330sf6kjae65felkw98dafks6tnxjw59u907g8v3j8t8tvy2j493ncuqrm6j6v8kqe7jtxfj4ut3snjgx65jz3wp7gy5rh3jmjjs06zl8hyjjjhfqjq0yfjtwrhyje75e00psca69hzngh0ng3hn68su6wvy7dhsev3l9uy9py39paxpzkluqafdvg0ps6phhtf0j4eyxspjmss9eykp6g5u7gj7ahvqe49cjm8kppfh9nvlnhg2cegfqzq5mzgqf2p8wkwd6asm9gc7mztwv76jg2zzvspvumfrhmc6jd25qkyhjztmlf0tv0d0h7x4442vc69qs2nnfkdn6hcy94p9uttvzgp56eealy5knlfnh9n2ly75345yvsk2tmgd3ww4q95r8apez5z9xxt6mudsf8cnwsg47ksj68gcep696nsm9vgxlrm3vfr526jyjq4kzfnmrlhjmrldaj092r7dpxar22rna5vhy2asmyz36fevw23vnec9d5v2r6xlyj8yr9eqst5ss5f4dukamdpjg606s8l9src74urkcre23pzgf6r9ap37ap3rw3nxuseqsyypu5earjfq92fjvuxhftd09tg4nyjfg54d5qscccgerjwdxfufyypnym3s68w9gzdfkpghzz64h9peurq8ejxujg2vdyzqht25x07vmqm3prnlnrkf6dtwclt8x0px5nah5295mzggh8r8rhn8z0076dggc6997jnmqd2nwndd26394tmdm9ju35820uwt3j6arwrkmqymzj72n4c62tvxeuujp3tksg3uk2dt8zezfcw72hlyad74n2kmtmahmktmww9yds02ecxxdskp9ud943zdkyy02m5fr4mjaf0lj3txa63lxgp3araqctvz393sd9gymkf7tnzwhk6yenm4el5aur87uuv5kjn9utck8rga994f5ennx2y2dsrtd7enpqywve2x4zqfckhqj94faw7edcpd94v7f97fqt0n4j3gnxqkl8fkuywkdkya3spcj3kqsywxrehdfd58mz23538hk7essfzzc8zvq3mvzjes08r66k58qljxmm95erew359l0vvmzppfekxwxremrln722vy94rjcq3wlxu6jlfxqg08gu9dvqrf3xkhjcpyymjxc8zsu5asnkvzkxx5v9e9c72yrptjzn8m42cm765tql5a7msynngtjcuyukwkxzgj02f22lmctrx7nje034y5epjp627rpc6gdzvcstwszgp0kwnj9qr9lr3mzv7mj9tkwfy93lgeyxtq5hqkej3xnngdguq2lu4xdv4vtjkwxp4u2u0pt5xfhcjm3rexdu2q7qdl6eg85yz02g2c8xsszvrqf04sxqldnxjpq4gzxwww2pc66mu5ehdnkuwg3mze2aawqq0kc3x65ntrwhr5zac50ys4jcrxr3s2y3q7mghv9p5kz5uuedtuvp8hmf0fpgn6luxs4exw7qsql2rmq4rhzujl2dn68900q2zy0plsvgc3njsgy7kh6azw2d3xw7wswgn432w4wt5uwax0pzq3kd8qey0gujmecggrgsvu05h5xhzymrnpuj";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "christophersmith";
      roles = [ "home" ];
      description = "Generated in christophersmith's account on argentum, in its ~/.config/sops/age/keys.txt, and held nowhere else.";
    };
    janettesmith-home-rosegold = {
      recipient = "age1pq1v05k5l5hqm8a55s8wypr4wwvgt35qlqnd6xrvtwmv39a2xpkd6ftm2g6et7rjvecyadsxkqgmpy8qaueefausq7xqx7tts3rxft8y7h6pjm2fqewhp06w5qx77qz3v5kwzcnx3ej337qyjaayhjkx9qcrj8d39ujfv0a9hp0mf5f60ev5fgjjl7wcywdd7efldetaarvd76rz2tduegmmucan5cg0xw44we2pwwrd2xutqdg8uvfakcregyfpsr663d4ek5h35a5uhh9zjeyv06lh27w4z6zc9ff367992a4evje0yjdhtzq66sc709tyqh9pyk8ty0q4krjt09v557vqrggxqrapv9vj46vu82pudcqqh93wvln0s8t28rag7mygd7nqejhsc2nxafm69wz4xn4dc3tytmcrv395fnyrpu5ryy3305rh83an035zxeuqvdm33d8at2fnmuckz948za3jsr0nmtq0guv8ctxrtsv39527z4lp84h532hspmq98d3dyrmz2rty8qknu0ckx5n3wvqnx6c8avqjjzsa9yj8jv5gr3x22kcss2t4jm9smv9sflrgs9539lt8xyr4qazl3nm9g49yrq32p4wzdvuqh68c6zv24l842zvdyk27c2d9muzy73486y749c8jsz6nq204ca4a8jk47clc5chqsept2pemhvk946scqywztjtlpnwrsdvzew8fnc3x0k4qsfqdrpyxcdw4pguwpcg4zxz8p8tlwhu4puertyrea6xy5kzvetkdvegxjtlhkathccxfsekx32ygfdwhy5y5p5359jsfhdqg3nnep3fhepqdqyeyk5tdm5tvmnjx9cm97eaqsr24avcggwrc094xpq329f7ez5sqe83t33twz5gs46vqx5m7kfcs0cnz5ugss0y77c5wys2v3fp6l7rs5r04rr00jt83gnex4nhcv0nz763ts4lljctyuqs2ejzgny6v5dpvsnes44jewvx32v9fdfh0pvg4sd4fs5kaasgc7gzdhng0jv2jnksueuylv9k7ejp9sy9d5myw8cfn986gjunc65fz63ghete5p24a24pg5r67lqen3ysgqr3rsr9gvzuap46hx4xfqqtcmsfvdr0fsrdav7zvs2s544qq3g0y2929p6q0gzqsxv8spncdkqavjckn259te97mveh7y8fscz02mcvx65225qqjld6wqh9eemqfjf4tvlfksx9rup2ju0mqmguc0yn0sk7gh9fjdnkt8meguvlxy4pev8nv2mwyqffwk3ttw8hfn0v557stp2rfrnylpxtq46lxnnpjjp6h4kzgsaftp453j2skxs9ag4x8rrv4428m964ccuytnf908rx5669nmpq26rc4uu8pj4y9z6spwkplu69pvjkezljyfxszev8h7d8vrn9v3ag4vw9xz4xzslg2xdaxxc9kdtfwvc9x37kq2d92cmcmzj8kja23057kqalzyutnnz5werfeyxvwrgdjltf289uptz5jkvh4l6uh7agh3d6rsr09scukm4xqz5f92t8nzv8x24897yr4ykg2p3mxpl49g0twpel4q982akphp6urc5r32m92nr74xwyxy9c3slvgtsuy2nuwy35rkdkmkggjnwrju3mzf7axaa86udhmcvm7krm4hufnp8trqga626u6ltztjkk9mgd0wxsevreswezajz9sc3zvq2ms8fasr80tzqpc8g9kxq58zlcwnwdqs8l6ny2yn5z90um0ze35meunymplm943zq4ek6mprspj50zdvd3qfsuz7etz2kpvqu3jpms68y2nudaawlpa8n70x8jngy374e9w2jhjlapnc03u2kuex9vky8sknac9sps0y62ryhfzr7zl424lsqkkzljutr2j34dpn3wudqxaatsvczp46qz";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "janettesmith";
      roles = [ "home" ];
      description = "Generated in janettesmith's account on rosegold, in its ~/.config/sops/age/keys.txt, and held nowhere else.";
    };
    runner-home-stibnite = {
      recipient = "age1pq1zv5xqwws05cj4fu9t95qkswt9ecculznzsnyt2veqrxuyz60m3vczr7sh6cpcgsazvhaqjrguaquvls9n58aycf3qj6328pr8vyh2zm3vcpdd94l3p94jwt806ruyhhjjlv6nfa2ssverxeqng24ufpxg00hv2eddgynxd5ggd39sp83njapvclesxvmmmqplvgj89npjrxwc8ry9z0ak4v0rn9gcyypkf948glkevyzt6uqe7p8j8en3jsksk5wxyfmc5tvqzasu82zep4h0nx3cqnq0hzq2aamrx82ycahksy9lwm8vfpwppyq7t6neen3st6ky427nyuf3qvjclqny04u9y2lpp3ygj6ufx2hz2zseunzyrpdm959svd89uj50z4ck2y657jupvqva7c2xxnx0ryt2j4k93q4fzjuapz3me7qumskzlaw593rw4y8ka6maua2sw5z098jfzwkzcl4xxjcrmms5cgun82ydq6hwf26nvsppujpj509wsp7qqx82dypkgcphp386a4y2v58gwl37yuaf3g7atg52uwhc2c7v33pqsfvv3dqdf66dggj2567dvzanpxhycryj5zq67ppfumhxscct0zz4dv77mkxgah347z6vdr5gkdlmcgp976t9u2mwtnsrwwvg4zmsjskq6drvhl64qe3z7rh8jjnl5y2sus5qh5m3k6cw6ay9znewv9tdafufnj92tmh0xgp2p6g89sc4yj5ur2mxevscq2vgj5jupc7nacnk7p8nr0dz64g0ynuqddepytk6vyrenq5vqswd3ug6x4t0a6qmgpjtllksyx0hx50d6ultfeyw99947aue9ha3duu6ernu52utcdnk3kcz9lftfrygswf8yu6taj48vxaqp2tfzs0l8z3xdv4dp79d48vctjsjm8j5ecjcckyqj243v482ayhxf4rpu5jgkcf5y24t07q2d6lgusrdaa48zkxpp7jcejnn9tt597g5d78csuq8n794ev0kr72ssec5dcjm3yfyf4ertvthw9ju2r5s3ycjtu8h5gpj8watrj9m95t7wwy4hqtkuz2eh8dwn66x5q3ncz85kah0q5f580m8fyymtr28cazypfp7x2qjh77s5ftfp7zmd5jdpnvgl6ptkfk5g46pg4ppwgtlrm96gqvqf04n2mk7jhn44zdm2wqpkuzkr8ucrjfa3ufkesd3lmy8gz4046cx75wdqegrd4cql5tyy7frv5hqxwc2c5r3d57d2z2pwnysf29nzmg0z9ljjazuanjns6mz6fxyjdwgqwxmcwr8jpud2p9xdp6xsetd09n4ggtzhc55kypngh5qshxu7sqeqgr0seztl6z92yycpg3s4gyhd4wxjkztjmh386mks5s762rttrgpgpycytvvcgs3ska74usedsn0j9ed7knj76e5aw2cg6kujdcclnz2vtgpwqs8wc5mqgjncp47ajkztxvqdgppzfdfq2quhqgw5nyvq8k037tg52rtjqxqafucx646ne58097y75vfdlmyyyku7yhy77unzva9wr9uqkcufaryedcm8mfj876zrtz0zf3l9sscm9rrldv422rqq7eepudrxwrz8mmeyvm4unqzuqguuhgjwyhtw25d68v043f2ec3cef9jfvd942g4ezjxk6tpjw4wesfg9v2mxfpaau4vv6gepajv79q3ap3dmdz4v78zm7pttwngkelmpq2e7cxxlwmnxmujh5kxaxhty5r4qd5f8txjzpejcgayj58cz58xdc4j25ech598tzhkshmcvf7cs95z3mhjh4aeqtrvuuqtp2sel74a8wn594gcdsrvnkxv9w66j050xux2cz92yav2yglhp7azwednggesk3y9y20g9j09ky965tgm2ch7jt5j0jtpqrscck90udefxr6";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "runner";
      roles = [ "home" ];
      description = "Generated in the test account runner on stibnite, in its ~/.config/sops/age/keys.txt, which the account's reset keeps, and held nowhere else.";
    };
    claude-sandbox = {
      recipient = "age1pq16sghdgrg9n7cgepdy47g54tug39460th8udk4zenp99ahsc5g8qq9nd9h7cswtuvpvkt2pw06w2urx9mv7mh3jswtpmxkqvwtpeevwdc0mmykv3s8p6kxg4jyla6htehn8l6zw7pufncekmuhdcmmlwj5q9yw3x5tq6cwypclugzcum4zfj3gnzd9p76jxsf3cqhdlaqy5h92m5h6cm576pz4228ycsfy0d4pf5kld7rva624vtgvwx207hmtfwgzdqqmwzu5jvsusegvtrk50etap0uu2dc2j3eexehhd9sqv5sygswfz9x5g65j6ccxsej3q7zyknav0yvs4fxxa2zkhxgrruyg96p0y5tc0wzx783cp2h5w7afsjmzpq07hpcc6vefgrcqc50szwj0ds0ue4ch4s9ce8jsqhg72gs7q2n0wvqehcn0a47zt2evd05h35teppc2ylhzruyy4gzm933y8zpk5fc02pyrz3ezh2dmjxvtq6ch02cm98kse3etgklefp6jk4az2zcz3ksc0vqyjf7xjat6tqacpuvndwz9q5q9jrkmqar4wu59tf3cujpql8uhw38rxmkledsk8fzrlgm30dcyvycus3a9nxt4t7rgynp2u88zy8wu33e37x8rxpgtf9t8vfpvmhpyymmrszk455fekmkgvjv5mnhq7wp3paqug5t750nfpp6x2g765e9ma9rgu3ra4vt52y7pdyu8pycru40k9y2zz0zpfah325js726ac6qa4m4ttcr3f74t2yf4zq2ytzytqq8ctftqerjzj48rqhnfydeye4uss65t8ld50gxj50yynrmh3wree669yumkda4ef050qf72pwp6ukyfy4tfngztg53z44fhlf80twhgrlws0q8jghuyfg8yeztvyfe3jj4vxxtt9famxfv5qdcxhj6jjsejrw069cs3jkp7x3jmzjt279zvv5xegct4p9qrnwrdcxrnur3wu07v89ulu6eqa5gu0spjeq2crn50w9pcu3cynrc5uxgq6sl8nssrsyzqcz55pjr0j2phfg9gnu8y5ndl69harm57lerj3965l9waycaskup4kv2ud4sx4shnj4h8zhttf9nhy3xlrj50tvy8n48km9twcd0a2uxjl6g0qu55jpqcx2rk2mds29xalefgcqsksw9wgj8gdgkd25rckdvgk23c5jyew8f75tmayjpr3880w54dywcf2m2a54pul6pcky494c8ve23jq0zdq6vpujgzs2jv3eqjnhnz452hryq0ayqmqhncqpq22y8zrx25s2tkmmfdxzmqql4hynrwq4w5wzlqzqe7ph6q3ruscmqhpmw49mu6km6nrzvxxvl5k5snf26eptmaemzqrvhtjpy5auvy2n4npurgxn2xzrjyv3mj5fpy3y75stvg9uqrnuts7ye89ppyysgxw5n8kgtd3yvjzryr97j62y8nrp7stc2xfs6zu4x0rncfgs97z6gmv2vhhtjrsyy2ag0xaj5rd2jwn4mar56ppyufnhp9gz582dqqlkyh5wpf3q0zrzfyjwq4ygzq5xpdsd3pz6cewwu5v0tm4kymfgq2zft9ummjpjuskj8qgcmda49z63ppx37z386py27gqznfa2ewnujcph8kepwl09qm0z20wagq9p82q9yq9jqs58tcs2tqsdghsdzh0mtxne5ug0kleu67kcufadhsphg9dlccdqd6spcjmx8wtdcj65tyu0nxj8cpse00jn5w5vxxj400xszuu2w83s8465ye2c8szk0hzy9zfaanvphy8zt2u9s34e8t9c2x7t4uqvejh9ddpy4f5wun6cz33ta4eaflxdzuu3tzqrdsp29265x7xpy6dzdr9rgs2z9gxsqnmzzlccq66gr8kr6n5rkyrlt4yt9fzv0zqygkvga";
      type = "mlkem768-x25519";
      custody = [ "password-manager" ];
      holder = "claude-sandbox";
      roles = [ "home" ];
      description = "An item in crs58's Bitwarden vault; the identity is also the SOPS_AGE_KEY variable of the Claude Code cloud environment, a custody the list does not name.";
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
      # A reader that left every file while a copy of its private half still
      # exists. It unlocks no reader, but it opens every revision of the
      # files that named it, so their values stay due as held by a removed
      # reader that is not destroyed. Once every copy is destroyed, the entry
      # goes and the recipient joins destroyedReaders.
      retired = place: select: {
        inherit place select;
        origin = "imported";
        procedure = "unrecorded";
        class = "recipient-key";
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
      "${shared}#GITHUB_TOKEN" = issued "github-cameron" "forge-token" // {
        ends = "unknown";
      };
      "${shared}#BITWARDEN_EMAIL" = identifier "keystore";
      "${shared}#CLOUDFLARE_API_TOKEN" = issued "cloudflare" "cloud-admin" // {
        ends = "unknown";
        overlap = true;
      };
      "${shared}#CLOUDFLARE_ACCOUNT_ID" = identifier "cloudflare";
      "${shared}#FAST_FORWARD_PAT" = issued "github-cameron" "forge-token" // {
        ends = "unknown";
        mirrors = [ "outside:actions-FAST_FORWARD_PAT" ];
      };
      "${shared}#FLAKE_UPDATER_APP_ID" = identifier "github-cameron";
      "${shared}#FLAKE_UPDATER_PRIVATE_KEY" = issued "github-cameron" "app-key" // {
        overlap = true;
        mirrors = [ "vars:vanixiets-effects-secrets/flake-updater-private-key" ];
      };

      "legacy:secrets/bridge/crs58-age-key.enc#data" = {
        origin = "generated";
        place = "workstation";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "crs58-home-nixos" ];
      };

      "${argocd}/name" = identifier "k3d";
      # The one label's key contains `/`, so the mapping is entered whole.
      "${argocd}/labels" = identifier "k3d";
      "${argocd}/type" = identifier "k3d";
      "${argocd}/stringData/type" = identifier "k3d";
      "${argocd}/stringData/url" = identifier "k3d";
      "${argocd}/stringData/username" = identifier "k3d";
      "${argocd}/stringData/password" = issued "github-cameron" "forge-token" // {
        ends = "unknown";
      };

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
        ends = "unknown";
        mirrors = [ "${shared}#FAST_FORWARD_PAT" ];
      };
      "outside:actions-SOPS_AGE_KEY" = {
        select = "GitHub Actions secret SOPS_AGE_KEY of this repository: the k3d-local reader's identity";
        origin = "imported";
        place = "github-cameron";
        procedure = "reissue-actions";
        class = "recipient-key";
        unlocks = [ "k3d-local" ];
        mirrors = [ "outside:reader-k3d-local" ];
      };
      "outside:cloud-environment-SOPS_AGE_KEY" = {
        select = "SOPS_AGE_KEY variable of the Claude Code cloud environment: the claude-sandbox reader's identity";
        origin = "imported";
        place = "claude-cloud";
        procedure = "unrecorded";
        class = "recipient-key";
        unlocks = [ "claude-sandbox" ];
        mirrors = [ "outside:reader-claude-sandbox" ];
      };

      "outside:reader-k3d-local" = reader "keystore" "k3d-local" // {
        mirrors = [ "outside:actions-SOPS_AGE_KEY" ];
      };
      "outside:reader-root-stibnite-32720546" = reader "yubikey" "root-stibnite-32720546";
      "outside:reader-root-pyrite-32720759" = reader "yubikey" "root-pyrite-32720759";
      "outside:reader-recovery" = reader "keystore" "recovery" // {
        select = "The recovery key's identity, an item in crs58's Bitwarden vault, on Bitwarden's servers and every device logged in to the vault";
      };
      "outside:reader-crs58-home-stibnite" = reader "workstation" "crs58-home-stibnite";
      "outside:reader-crs58-home-argentum" = reader "workstation" "crs58-home-argentum";
      "outside:reader-crs58-home-rosegold" = reader "workstation" "crs58-home-rosegold";
      "outside:reader-raquel-home-argentum" = reader "workstation" "raquel-home-argentum";
      "outside:reader-christophersmith-home-argentum" =
        reader "workstation" "christophersmith-home-argentum";
      "outside:reader-janettesmith-home-rosegold" = reader "workstation" "janettesmith-home-rosegold";
      "outside:reader-runner-home-stibnite" = reader "workstation" "runner-home-stibnite";
      "outside:reader-claude-sandbox" = reader "keystore" "claude-sandbox" // {
        mirrors = [ "outside:cloud-environment-SOPS_AGE_KEY" ];
      };

      "outside:reader-admin" =
        retired "keystore" "The private half of the retired &admin reader (age1vy7wsnf8eg5229evq3ywup285jzk9cntsx5hhddjtwsjh0kf4c6s9fmalv); a copy is in cameron's Bitwarden vault, and whether another copy exists elsewhere is not recorded; it opens every revision of the files under secrets/ that named it";
      "outside:reader-admin-user" =
        retired "keystore" "The private half of the retired operator key, the &admin-user reader and the clan users cameron and crs58 (age1vn8fpkmkzkjttcuc3prq3jrp7t5fsrdqey74ydu5p88keqmcupvs8jtmv8), derived from the Bitwarden SSH key sops-admin-user-ssh, which stays in the vault; until they are deleted, copies are also in ~/.config/sops/age/keys.txt of crs58's homes on the Macs and on the NixOS machines that decrypted the earlier bridge file; it opens every revision of every encrypted file from before it left them";
      "outside:reader-dev" =
        retired "keystore" "The private half of the retired &dev reader (age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy), derived from the Bitwarden SSH key sops-dev-ssh, which stays in the vault; whether another copy exists elsewhere is not recorded; it reads no current file but opens every revision of the files under secrets/ that named it";
      "outside:reader-ci" =
        retired "keystore" "The private half of the retired &ci reader (age1ldx73kk4kvl3mycjdhngxrrv69wn7cvhreqwzl0gphuftnj5pulqaprgel), derived from the Bitwarden SSH key sops-ci-ssh; it opens every revision of the files under secrets/clusters/local/ from before it left them";
      "outside:reader-claude-sandbox-user" =
        retired "keystore" "The private half of the retired &claude-sandbox-user reader (age1sfddwr9waenu8du9mpxj7l4cfz7w3pkng4tc6xk4k4z09wj9tu8smr9xcf), derived from the Bitwarden SSH key sops-claude-sandbox; it opens every revision of the sandbox home's secrets from before it left them";
      "outside:reader-raquel-user" =
        retired "unrecorded" "The private half of the retired &raquel-user reader (age12w0rmmskrds6m334w7qrcmpms5lpe3llah6wf8ry5jtatvuxku2sarl8ut), derived by ssh-to-age from an SSH key of raquel's; where it is held is not recorded; it opens every revision of raquel's home secrets from before it left them";
      "outside:reader-janettesmith-user" =
        retired "unrecorded" "The private half of the retired &janettesmith-user reader (age1mqfqckczkulpne7265j5cxn0pspdlxd3d0kav368u2c2fwknnc4qe27dec), derived by ssh-to-age from an SSH key of janettesmith's; where it is held is not recorded; it opens every revision of janettesmith's home secrets from before it left them";
      "outside:reader-christophersmith-user" =
        retired "unrecorded" "The private half of the retired &christophersmith-user reader (age1xz7gmqx7m0pn8u2nq8x05efq6dj52ym6c9gat5xj4am6x9sauq6sfzd2fn), derived by ssh-to-age from an SSH key of christophersmith's; where it is held is not recorded; it opens every revision of christophersmith's home secrets from before it left them";
      "outside:reader-runner-user" =
        retired "unrecorded" "The private half of the retired &runner-user reader (age1e4stxh6x4xzvyjhc5rg3vj2e4u5696mu0szccaxeg5hnuw65duvstap9n8), derived by ssh-to-age from an SSH key of the test account runner; where it is held is not recorded; it opens every revision of runner's home secrets from before it left them";
      "outside:reader-fleet-deployer" = {
        select = "The fleet deployer's post-quantum age identity, generated on cinnabar";
        origin = "generated";
        place = "host-local";
        procedure = "rekey-reader";
        class = "recipient-key";
        unlocks = [ "fleet-deployer" ];
      };
      "outside:reader-fleet-deployer-x25519" =
        retired "host-local" "The private half of the fleet deployer's earlier age key (age107c7zd4v6wm6t3f8kfe87ly4y2f4zh2yeg34n0n9addc6fzfcf9sl9mpaw), kept on cinnabar beside the current one; it opens every revision of the machine keys the deployer read from before it left them";

      "outside:emergency-root-key" = {
        select = "crs58's login key (loginKeys.current, the RSA key the vault offers as ~/.ssh/bitwarden-login.pub), authorized for root on every NixOS machine. It also opens Tern sessions on each host whose record in flake.fleet.tern.hosts sets acceptsLoginKey, where it reaches root and from there whatever that host can reach; withdrawing it closes ssh and Tern together. The earlier Ed25519 login key, sops-admin-user-ssh in the vault, is authorized for login on no host and at no service: gitea's copy was deleted, and GitHub lists it neither among the account's authentication keys nor among its signing keys. It stays in the vault, not destroyed, as the source of the retired operator key (outside:reader-admin-user), which reads no current file; the vault is not its only copy";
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
      "outside:moshi-login-key-pixel11" = {
        select = "pixel11-moshi-rsa in loginKeys.phones, held by the Moshi app on crs58's Pixel 11. It is withdrawn together with attachKeys.phones";
        origin = "generated";
        place = "moshi";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:tern-attach-key-pixel11" = {
        select = "The key of the Tern app on crs58's Pixel 11 (attachKeys.phones), which may open Tern sessions on every session host of flake.fleet.tern.hosts and so reaches root where the host's record says reachesRoot. The app keeps it unencrypted in its own storage, which Android's backup includes by default. A lost phone withdraws this key and the phone's ssh key in loginKeys.phones together";
        origin = "generated";
        place = "tern-app";
        procedure = "unrecorded";
        class = "signing-key";
      };
      "outside:tern-host-key-stibnite" = {
        select = "stibnite's Tern host key (host_key_v2 in crs58's Tern state directory), whose fingerprint flake.fleet.tern.hosts records and viewers pin";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "host-identity";
      };
      "outside:tern-host-key-pyrite" = {
        select = "pyrite's Tern host key (host_key_v2 in cameron's Tern state directory), whose fingerprint flake.fleet.tern.hosts records and viewers pin";
        origin = "generated";
        place = "host-local";
        procedure = "unrecorded";
        class = "host-identity";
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
      # but it opens every revision that reader could read. Those are the
      # revisions of secrets/shared.yaml and secrets/test.yaml until the
      # narrowing that retired `&dev`, of the two step-ca files of
      # secrets/clusters/local/ until they were re-encrypted without the
      # `&blackphos` reader, and of earlier files since removed. Those values
      # stay due as held by a removed reader that is not destroyed. Once the item
      # is deleted, this entry goes and the reader key joins destroyedReaders.
      "outside:ssh-host-key-blackphos" = darwinHostKey "blackphos" // {
        select = "The SSH host key of the Mac that held the name blackphos, erased with that Mac and kept only as the Bitwarden item sops-blackphos-ssh; it unlocks no current reader but opens every revision the retired &blackphos reader could read";
        origin = "imported";
        place = "keystore";
      };
    };
}
