{ lib, ... }:
let
  # The two earlier keys of each running machine the fleet deployer deploys:
  # the classical key, dropped from its key file and kept only in earlier
  # revisions of its stored key file, and the post-quantum key its replacement
  # keeps second. stibnite's are recorded below.
  earlier = {
    argentum = {
      classical = "age10yhfnyhs4u8t35wruqm6ts7vu4g30489mzt6vtrt95qk6xxkvsfs9f8tew";
      postQuantum = "age1pq1y4vtjl3cyz9y43nqjlzkg767tq5fv8hhf…";
    };
    cinnabar = {
      classical = "age1j3wqa539kjrdtthzm8qep0f2llsycs5wz8g0v7596jrkj60qjdnq4acjaj";
      postQuantum = "age1pq159rmjcnvwgvpj7anvzcphxvu6tmyjaxrr…";
    };
    magnetite = {
      classical = "age1a7a70qcpjemlvk6q4uaf4k77p9eq7lj7wcal5jdj3xuetznyqdrs3mfnsf";
      postQuantum = "age1pq1dxshvseq8xtx48g03xh4m3ncrssza42tf…";
    };
    pyrite = {
      classical = "age1eajmgz9zvq639zjnmqcaklst6u3s7un8k68nd4klnnlswgtrnylq7twk4v";
      postQuantum = "age1pq12fy3galmhcutkfz77qtrkfgkk2tfcz4vv…";
    };
    rosegold = {
      classical = "age1a5wlgkx7q0xrhs20eye8fz6cg6famvcljmy3dwf7ztn94zn6k4fsuu3fcg";
      postQuantum = "age1pq10d2ekmm95qpcvgh3q5ahy09ph726j7uh3…";
    };
  };
in
{
  # Each recipient is sops/machines/<host>/key.json; the private half is
  # sops/secrets/<host>-age.key, installed as /var/lib/sops-nix/key.txt. A
  # running machine's key file holds its current identity first and its
  # earlier identity after it, so a rollback still decrypts.
  flake.secretRotation.readerKeys = {
    argentum = {
      recipient = "age1pq1d7vetmcs82fw3z2n77tq5c4jtrgt9yx4y9rzx2nmcehtlvyzmdgp50dvjdpses9t29jnmdjtfwt9lykne8y90dczw2mjjvwdldrj3x4gw0m6wv7lv6p62eg535sqhnyvnzfu4xnpqjs983aarhg5wcqrqv73zm94vp0uuepmz89c5vlhvk04e9hyy74mywj2ynmq0z4e2u5m5rhgsk7n5kq9w5shwnf4dpgwnnr9q70rk5xd443qpz2yycvpfdagzupj54jlyyfczuvrn4ejkvxpzdqe9lq8lmdj8qr9c336ejzdsfcfp4n4dr2s6prhgw66sh09zrrhj7s7jaa4l439cgwgwnx3mx5ys2qu9y9rhvw8y5fm0r556ceg7sfcqyqf0jd32h4d3dv542ztzktlvmv8qq29qwctz3nzlp6anf9sxenqa7jc2myacpnaqgtpydelunttdjq4pw9dhwe6rsd4qkf8plzth2vmeszzzg2vsuxqjuxtxxrmuzeqx632zv7vdy5g82uly6xqczsj50p48rq6ujsqt5esa9vclwqzg4feevh9ykj6w6gljpv9zf5xgqd5x8ax93dzqcytcgn8mwtqtjmu3s7segnkc5wp026zmeu8ywmgh8ewjvptswz5vqnjrzn48yexrfkmlgplcw5axkg8y5uvrsrl48ju3ywlhsjagwasuywgtgrg3rvttz9m9at0wwgfnas8t66j0gxawr8tyxfvjw49y7y8k48hpznek49zw7xz2m5xts4548d3p0ps2u0gg7k0mafe8a48ckgeertxz9agv4t7zlpqz0gzpr4k32lay0xtsj3m4tpg8r6qyl8l89rjuz6vear75upfm67mh7h2ffx7f92j244fnaqsqcx35dzmvzt05ep83jcaycyt8vkm4z28ft9yygx6gptfq5d8dpv3rga8gflkg239yzcvdwmfx5kp2emt8fxx4j2aveggyt5zmhy297u4ylrspd95vgaqgqu6zdnkh4yzgwyl8fewyd70utrclxw5cunzs8pxwakkahxdudyear5znymxdwygvsfggye864yncmfc2ads83zx5rqkxfmgc29q36rcdxu6cjzv6k7feq2mwzmggutk8qrwwzw4wz4kj36n782sapkhn9rfzq9hh30fla30whd55m784yjtxx94dgmt7j6zyd39fdck8ueqs9rat9eemzkf5u9t6vg9tdwdfz2x5fameecec5w975unyq2sww3dkanc2ja5dz9k7cjjqlwyk5nkwz2y73uwaud5lp8mkv205w2rpface2stm2f3w7phel72xnre89lwsrzwqqexky74vwqxxsa0uqg6y5ycw3rmcchtf4arjl2fr2tf8zndl4r6dh8j2lphev4nqm8zgkqwmk3590s8tha0gtp8zvy29a2px6cy24vecn93kvw6uavz394h7ua6rnp4fr9z28vcw2h5mzyfgq3mqz43w0ahc6jhvs4euamm4qjyf2y3qe8zr38zyzywp4a78adzws7egjt8zvjjuvu0e5ed2pam3x4xr7lw809u99fygkeknr3jlpkysu3etnes0gy4wnpjlsdfw9j60efmss5uf3q3amykltv22h04hdngcnkmx39fngq7pejsqpgen3jgpqw7dft5r5wvzxrv227g0delkqf2v3vg5uj9exmns5kzsfzdpz8puux784k233jvxtd8zk8lk7nulflp52u77x4upjcpxmt5k0x06s9yclxwyjazf65txa97hrz0rw9ykqy89aqtsxnqvrq7vtls57mdysq390recymydyyxh0yzylrhcf6plyp5tyw56f5zw9mkqgcq7nkkcxg870gf50usce5qzyaz05ge2s2zl40mc35na4sn584jw985cu2wjatddwwak3ueja68gdcnpcty0sxz";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "argentum";
      roles = [ "machine" ];
    };
    cinnabar = {
      recipient = "age1pq1wq6u29gfnl85qjel73ctqszm80djfzjmx74n4vtcs8rz9wq04m62crfkrxacpvtqzfzh2cnp6vqclq2tqytvdgh2nxtgkznaznfxecdvp7u84vqem3ra5rrr2ca2lqa6ws38dvewzp4z3r9w82e6z6lvf5gtyzq2pqcnusal3kpgst4m4p9u0znymzpwz2cnpwcheqrvjrtgqxslyqtf8w46vu7rhwk3p8gs30ujjv2785ju4lg5hkvy9syp59kxwvu93f3jsrmsppvc5dlt56ax5wes77u9tv5yf7jchlly029cyyd3094z3l2ugnnny3q9trggynz7cazxnknygunj9ht72c4wdd3ngfarsk24kz4tg0pgw58djq750gm58etzqufnnw0ww2k6ue6t5ju5wwjkuxzst789t3ffty48gpfh3wghh2u95pl5ejptf2th6aqrvjg6azx42j8sqx5fgxuvuuce2cjt5j48hlrtzk6lmsqlvgctfckfldtqwgg6xchxuppl79qflm6mfccen2u2c65ygzrkd54fu5cfn9rf5cg2r36dk3h6ljd9safc7anzvx6tfzjhww7fk8z6k76v2p5y0dl60t0lyx403kv3y9qr0a7ewmxr4fn4py7v2f97k3vq496mc4ulgds2ts48nzr5sjyyr98v3mfs2rvkxxq8j2ftkntk5t2kpz738885jf0ehfec3mrulrmrrp0uet6u7qqnwza9rjdrm9r5whnnj44t6f882fsk57jjyc2xc9dkcpcnrnq5rhqq4zp5d07zscl42dlj55ylv4rnv7r8vz6trgasju4t5zp2xzsftvryttn6ghrfkzdq7dunq8ycfhcfrlcteaujzmelhqnvhqrwreg923fvecmpd9l9qcllvxt2a9eytlu2zug6gvw9qnz8t7c5mzefx7mu3d403x8nedyhkrry5pjegc8rw25z28wfqasvmkuhcst3ahne8swhxd0lgjkmssycxw6yjhl8p6635a78gc09uktkygxyvmsfs7k38wmh5l9wyazrmdyx6kvhysp3x5g959d7vztscngr8ushctmxfst4gezz5yw9vn7xjjpuvr4tend76hzk4kz906ppqc7pf546qm80vunmvwe2kx9hwyyx3z8jq8dl5z8hqqrkns9s3jzgr9yy5s3ngwcaw9s5wete2lx8qmjqwzfk998qzvsvy96nl9vt0stwrwzcu9n3pjvk76ktnzrzck0zghqfvc3j595yzs999x6necvy02w0kep3xxpd4vdszg5nw3pq2h52ssms34twhdveltxyymtdqt3wqzctrz4mkdwycwthw0n65825m34hn3vkgyqfzkn9t9w2v04zc6hcwqrrlsfj9gqgfm4g8y3l3p04k4rpq7fqzfc5jwje5w94xcyp8fuv9dqqkrhjhrnajufn9y9vaqm3elkyc4p5tqg9egua76p3jyaw9qvvkwfct9hutx3dgxn6366wlzdrsqw205tqymcv2e3vk9wf45unfzdxqqa3snhffqyem8q236cvandt3kmeynlzzcayns5y2ueurx2x54h4qr4ugxscmqc0rrf2ahw2taux0ny6uk273gpz9ysua0myy0yayj887wql7fvnpyregas3pfve9jjshwhydvjp0qapsly33ufaq86j7vvr0udwakckvtf4q34xk5lvk7rguupsyr5efrkpr5048g6fpz98cy6y3psnfh4uyvkuynnh39ukj6ch6sqfz9hz880nzmfvajcgav43lh3kmm7hck5qyalhf2w65z5wjvyhg0960k06k3cxljmd3we2uys4qune520257acdne3e693ay040vr2hphzck8tt9sz8cwqlht43mwyrf0qafr0y2ru20jtrkey5655n8p9pjrmn37x2m3zzcu0dcvm";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "cinnabar";
      roles = [ "machine" ];
    };
    electrum = {
      recipient = "age1pq16mpv6v7rqs5z24h56pjt34v4psc94qpq23e3qwe4k7h7kz7qx534rgcvpppkzq9d2xmshjkt549nl6furf6spzmr2q6a5wdf26u5m9m6y3w0epqeugl09x4exgstqc48ct7tvpj8ce88vtrnvgsny726t89xgwfxqad4x2yqn76j0suegdfrp00e7xp3t5ydnxtj9xwxqm9tnduyxawn2sgh2pvg0p0ghfq8e969my0uvcqdexzr4qyerxdaw6jaa2qj79axkfvsnruj3ckwqzjlwunppv528ransksps5y4gte4qwhwj5r0amq2z0wch4es0gvzrj9235y6h6zfj9fpp2vaqk0qan8r9ermhz327ej39vgw5r2w2eelvetj0y99x0z4ey9d5jc7gczclmqcd0sr5zq5z84w9xmfnvktmgswlryevt3tdtcq8yxxmsxxd7zkvfyvuclfy6v6j0zmy3ema9y22kjrldy92h6hycpe8xr3323enrgysnlftz8twzvkku3xkear9n6twvrrthgtw474rxzx4mrl53cf4fjzgwgtf07tvc6gvaazu66xyx5kntz9x85vr2jcjcnlswr3v8yg84uydp2jq2443suw3v3ehjfp5708vtmn0jzljc634asszvpkkq2txjf9z35wdjjuut2tl9w285a85amr4quvm4pcdj24cf5fr4p2zzvy4ze6xyuwtzdpxaeynrp2j6kkpgrz0mqp0jyy5uy4q7dsy7naxqa99wjck7untxgqwpscga3k4dwkxkeq6afv4yhvzr8c2hml08ycp93z6v6ruvd69velddh2kxay6ypuvsyq8udpzkvked9py2yu0c22u9z23xurreqlkguyayvccu56n8a6ax5v8n6z5drwsednh523yk3p4h7qcsk993xd9vxsl6v2f4ymn0pcxen3q4x7mzwy0x9xc0x2z27ge5a52v83wspecy2y2a33u62cqr5js00usd6hlc3s8t3r88vhdknm2zgx38yl27au66y4p34hk0kfpz0tn9xwa9cmvmr89kxgy3pvnscqlqa5wnz7gm6txy030j36xsppyxrud649vkahmjvvw4jys8ckdzdvmw2kaa34vg8srvat3fy73t8xgdk2m992uhj5r0p5g5u4y60qhfrz5w9g79d5gyjqqcvlh23fapp5sxt9dmnm4a3jgx05gv720395lt52n3k85gttczmkwgrdmypjuy2cwknnfv3mcda68y089hzca5c4wszucqzfzaaxefnw65uwqpfgcqnfy2gad35zyd7c7a2putmn23vg09m8ej486am4v46mnj5r64ytj02dy5057uuwwfcl9xm9xjkhr6xlqyv7an9vspau0t922u4y3lnfpqmlqfkc82a7t47vh243eqcdtd9k2jg2nwtdjqc8dcatk300pwtdhsak82xpzn9r66chflgdxw86asq8ygswfaj9y2845nrhwrvmn2s6hjc3k27f3e9eh0ju5hdr9w4lwlqz9g5nwlvyc6vfg6uy24vktef295ee8wgc8lquke34x3s44wn23uyg5m9qkazn9rh9d3fpce6tzjdy3m6meckr0vmltjsq7e2d8tcmjlmne2zqwpdgzxgdh5snjuxg6nnr94xgx4kgngxjnvyds8jfsu8fkeszpgpjvupuh2p0y3783ahsp4h7trmz8sfsmee6aeqeewf485l8p8h74q4cuq78dz46pl3qkmdvczgarvft764eds9szquy080t4nwmce3nuj2ds22xk2zpsmykhq27f2w70w4v356cyx55yhp7rpzdzfzs4eyg3j2rf3acat067q06cmtzj7674nu547l95u2revlwuesglaqp4e978e0xv68g58w9hvkc4em27l7jpnvj34t2nudr7969u0mtxuqzqk5y";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "electrum";
      roles = [ "machine" ];
    };
    galena = {
      recipient = "age1pq1qgy4s89yk5ngp2l62j7yl4x838z65kh3t5czt90nw7nml56k84f63pf4gsggw0kyzqjwlangwjk8e65cgu3a2vt37d38vx5gnl69ngqzszdjkn2srw6r3ute324rxh4x3376wh6c6znhtc7q7xrr3ppg4lghvjaq6sdxc9s0saftuz4py7v4gyh8676jj9m46j622al4emquzvfl8p4jmscy00wtvsu3ys8ezj8pw3dqvzg0nztknrghv6z0tt7djjllh9nn4qnu6hgpzyrxk2gkkkjq4c3q26fnlztqcjq8qmy9dvw3ayc0at260z62rmdq8zs0cs8ugjj3hpfx54hmdc92fy27ulp7539p2v4666zeyafly5lc4fnwg6n8awcj2rvj5hwgvlf5g5sdeazm7mfsve54z4g3nfsyxcse55xw4t6hcr2ugrkms69aaxk7n32axe2fm0r49x5gwwx57vpnz5fqm9mc606x8n99xfavqxue6jzdz3apdjdjct29t2vet3dneuz6cdqmta2k2ezxz52yeqz6rucgnx38nj5g95vupyjuvpd58e9z80uz2zrnwjz75fdhz3heau6msdck58d4wuyzf2uskv89yxkpylj82tqvt7dn336qq6knpa3ha2fqljt3p55zhx09f088rs9522z9rd6hv600wzgyuqy8yq49q4dhrx7fc8snxdfgcphwtfxfhfyfhp2pf02ncuc3ask0yjqrqnmhxlkhpvcfvwl0ulrvyquehp4f0m4nwlvpksg3jk0nnz5nxmzt2cpyesu6cwj0z74g6verqyjhcgnce3ks3ty8lxnusxyzw67g5uf84a4grzj9qchqxwqe37f9l4jnka6khpfgsat0xhx8xlxtx4sc2fpe9z8cqddrnh9lmqeujgns8dpq3svanz2wydtdh4qy77zhs0a0fj3mc5nr7k6s9m7xhaah9mr7p39zjgg0jffhp0jzda3ye0epg5hqpj80g0qsg69swc29clmcvuvfx58mnfzzsf4m3dk6tql7npg33wj4pqkp2eyqxtkkgxrwsued793ttcqt09mj2vg99atyq7ev6342nqntzgf67dpqwqu5yqyaxzatc0pmk0zrjj65wmy2wffgxhryqs9acfkvsqyk459h2tpm7h9mfap67lyc5zej8h94w2450fsu64c8r0r2lhycn2eudtawwzun0gpltc9hek09qfjrtfwrcg8ms8z2cmvh7nftzuhvcmq3g4l2uefll4v3kmgfnrrwkl0vfjrgrk2hxkj3dhn58suhqsgemdkf6scth3ng2l8ztu9zvm4e7z4z2uuurpcc6v8fwqztk6qg4dujz56f5fdul54uj8rejkvdrdz7j9s44r7vsx6yt35mkrzumdtct65ryssyzj9hn984cxetq5h2hv3u5kcsrjh6duapvgndgarqxuvjmt6n5k4gvqnq4d90wgyyxfzar7533cey9m3weg7k2q96523dylzhsyggglr3jntvgc4dup4z5gjvj6624td94p8wc69m6c52geq5t0m3pyzuc6pn7gle4d38d5vkl2wk5fh9x2809w33dyenx66xlzet5dqz5puk4flm77tpz6gssf8gzz8pt8j5md2axd36fd669a95zs3ltzwcm2mzv4dajgxpngm92zmsd0cy2c5qh8p6s0zmymphrrj4jqmhcglxdjq95uu9xyghswscjj0ga9t6fgtpvac525de033xzn3egs79x7tlvnp4mqwvrl78wqgcz6v2j3ux76rj22nnx6h9j5mtrs5ktctqp2xq0qd94vkwguh6uaxwt8pzjymkp3qy4rvy37r4cyxqgrqz9hkn2njtmh2kvlk5tsw7lqvfk64qzznw25zlfcmr5yegpyhn4chzz2c08p0kqff6rku2hureqs3kghea";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "galena";
      roles = [ "machine" ];
    };
    magnetite = {
      recipient = "age1pq17ca2qguu5yhc2ql2mqjr58rn5p6m6kt9qkvpx734ykt9v2yvqx2hm28ycfllcwcmx6ctv63qyxne6cagwnx7sh7wejgr2vpwt5t5eyfjfztwqe3nj656t5dx80yhwcsy8amrg7jekhzyjaeuexf5pxlqnukugu3rrf3kr36mthr5466vqcvejy7p77jp7ksz29cxys4cfu96d9e97qspu5dh2m39znz5zqqxfpvkql934j9ltzjg75rvfjchgepllpq9akqwsz2cmhqxnta5sfsenv3qct9l72djl09yd5tfpyyqq5nkf7yup5sgpdcpjj8mzdzkvduw4wrym2e6csnkg8z4sywdsssq0u94s4vr4gerqqd78fm54xy5zgy27lzj9lck3nufz2zl7k4vm4t97s4k2nvnw6hgvf43se4y5u6rz53tj7lhqur9jjvrvd60kvdrjavj5j7h5elngfcenflyld6fx6ehj0dugvpvdpjgrpas7cpefxy8fkyxz0u9cg2q3jg89v25zfay3mqx4cxmqz5fqch00vt6s6acqym5vm95pje7z2x3nyg5xjekaauxwvp5r0teq2c0heuna4yyxrxcvdlatzrw6rz3sgc2y0dp5pcjkfgcx6ackxxcag2zf83pmqytstnmzzhle9m8a6p95waq7nh28l9kymuqrpp4a4gg20qgv2wtgcnweny7s6cz09unplmk6k4y3xf3ff3lv7c69gqzf9gfpfysjr0qwx0fcd3phyrxsvx2pwmyrxttwjxsvk9mq6vn72ac2fnms2je2l3lkag2tktpfz5rn2p23kcwvl0fr0y3qajy296x5gnvsxhh33k23fd45kphlrsnd65tgf86va2yag4swkkffuytn9gtvjle934d7xakafspsgxt989r8v7q2kmx7747p6wqqeef5gguvvnj2jfz4stf8jfp6xkxwuczcwctckt5x43yn3vq3jtrkq5k0j3l2cdfx4jy9gj4txa3ejvezfcufgft0qv32cez8lpp8nrfgzaef80kqvn2ccq9ztvcdm9npkz5s8zck9lejus7u95v0pujz204p3wsl3fm6dcluhmk396u9hf4v4jy8zs0tx558jpxrjfnjcfc2z6xgj3hnqevvws2wh0rhg6l8j79tq77hyzdl2f4avcse05r8ttcqadr2knumldp6ar9ps9548e44z9jp2jmn5qr8j5j4awn5cp60w0ysp55l9jm2vyh0z49sr62vxvs4pw2zwdfz4n5h6le426cfphkgquvpw7p5gc59h3ttr46p3zl0g2344fjgfv630j5zf5q22u90w3erwdcnq09zgxp5cfxk7tt89dvvp3cqlgvvk86vmhqq736het47s63hj8j9xafq2e5lj3gp2thw2sya46c5m34gvn2fs79h562ymqxhakedyvtrnsfrwu6m5wrxkrqdrfpxxk3jqnt3pnayzfj962qa5nudf0jsg3swpyagynwx3vttenf5aueqfvwch847pr6ne7t9wjct2a23dknkx0mndsuamvh7j5yvj939fjpvcyx7a6nuvucsygn8zcrzj6xwflfuasqqv53fdsskykx3pwe74phvuph0qpgy58mdz0dju9yjkxtwavtc2d9vhrg2p2x0jfffxssjv6lm4s95dmmemtujzx4ps9ay5gy0frshm8t9jcc4jljkf3aejffghgk0dkq2thnfffwc7v87qyavlggal52fca9xd7phxjxlcts3hnyke69jcdw0pr4kzhu925x9x6ydxgpcm3j3s2t4ddqextf2ha6ylx8zvkjnfwmvkccl7tz9y2ymmy9hpkcdn4u3xtqywan36tusncm6c4zydlrhh7j53usfr662x2p6dph6vmdsjsasqurrllpnpj40r2x0af99d82qcu3wg28umay";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "magnetite";
      roles = [ "machine" ];
    };
    pyrite = {
      recipient = "age1pq1k69pd6jc25ktfjqpccsx0xaguygplvv52ny8dfpdfsrwnuzzg6qcdku5tyuy8nyn68qnqwz2hvwrsuuysktve2ul756p04dx62qf048pd3dukw5vexe3737y7wth0sz9e9lxfye2f9y8q667sgd2dwdqr4u838jke8x3559rz56mg789x4uhzeven292dktthqm4w8urv20pyglw49sckvvnvmtfqd8kfmvusktkxyuuk3q5qp5pfuexyxvpzhvcum9lwjqws46s85ce84z99p07yquua5fnymtseaype0mjgcq2jshnecrstkxxvuvjq2e3tfmt2n8z08parh9q8uy5tdl0tpt2cxq4ryw2lyayaajx8n2zzsm8z4505jd5gqsyde6rtgc3hpq575awc4yv3afujh0s2k58t9tgg4r0gg2pkucvcqy2489w40vj2ehn6fs8xzft3s0rc4v8v89vvsxndsdufavka2kkgjtu2xwfeqra4dvzrdum6z3jpf2a5p9cvufjlhrhny297kcys36z5dy3aqlytfj3sazvp3qcsqhny2m7nytr7dz8d9zru24fwhd5gpxwtgks3zfr8hpcugxqvtny90q3qxtehqxwnhthvrg2cfvj33pcd34h25s0scghru3yhkrp4xkxagam85mscuzf00fegmlugqlz6wchexvrvjtkfs4hqxa4vsqngxnwrdft6rgn40ppzgt8va5rc90wnwmtvrc6jkfh2escprr3hpj2pg2mek4qpdpmjgv2wvruvkmvv7cze6rqa7wx3nhzjw9s273fsccvll3chxsz09tr8rg6jsjc7kpjxnjr5g4sg65jxac4sws8uhyncfdccwnkhw0yr8vt7eh3ztpmcv25q202wghjxt762qk6dp7wgny5pwt93r4z40r26rz94cs0x0tkvu2mj8yjw0zr8yftawcp3qwqgv0yxlshxntcz20f3vys804qmuvfthzvxvwy5a8k2qt2dyg893024p80jl4q7gd0932ldnpgmr8f9lsqefrp67dv0zeyk7pyzkk4qfskpt8lmzn63qrg77augzjyv8sk5hlsmsh682dhugfnfh6tdqxuey73svah592f7s242hwery6mh8svxwk6c3w0gzzjgkmez00hznsqguf0sg6m6azvpx4evu3ux80hdw82f3evjydzhk6xd4cwcqqkz3xr4gwy9y336x2xq7mt5ukw7s09g9437ygun0su4uplc852pghrz3tgsej5v47ggamssejh74sjc9zcxas5y0tcte0cqcyt2a473g7qyddpdewx3wyh429xjzhdzvuex2yu788gs97f8na3u2dmvspaygysyrwrvvxm3rgxuwyumeyr7c6qxa54q20frzlfy2ts95gu0m9ghswej4gdr9nk2squh3qdsqvhl229jp2ehwedqnztx63vu7j8szwznlxuw2ctw66kkhz9d3px66khjk6n2sayu7h66ujnutctggwze9yvk6ww4f22cgrll3wvmxps3twwn9h7lwyk7jecsvmqntzfxr38hrcfuaf2w94x89s9ms09e98qvva4eg6fj8rwjjn3s8wvrwtny5g0xyxx8wt6prqh69wjehrzxzrr76j89jyes9w20hk40dz8hxvw99r7cjy5dmuhlxj2zcpkgfyyk6hlfjjwewk9ulq4kvk8556ayx8t6wy6y8yt59rhtcyrsn8wpdt23sqmdgjjt3ps9tdgsuxchv6c0l9qnemst2eyn3gg8qf0nv3s8grezdahde5rc3gehpnr4f4kdaqgyfsqttfm83583w3vvw4egvs4nvpdqqh5zfy3eucv88k9nsjm6nq6u4lv87jumawhdta3c2lyspqqx39m4sf96qps35pwea2jmm3pvdpnh60ns2n98mllkewuf5zc6s2r";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "pyrite";
      roles = [ "machine" ];
    };
    rosegold = {
      recipient = "age1pq1p7wf9wcxklpzz7v7xrx9rppw24ygenr4tvcssk7mgyv8qqwz8vpjxwe3n6x3rxcnwam5l9sp5e5ssstjjewxwu2gm3fms4kqaqdtymmr23z03zelffwvzgtkrcvgvwtq22u7yh9ue2eu89jvu8u47us5pspcfpyk73rdazthqlz2s8q2whzcjqmnsvmlulqrt7e9fr89rjngxka8lveax254zvz8ht0zcyl3k5dlrfkvqqyrmu5j8qzjrxpdfschevhlr6n0re4rj8qvy3xmed0va89gn32gx3a3dkjhs9rfvn5get9xy3g34djty709tjmzydp7s24dy330ppv8m62mwm0njhj5kekz5emfkkj8z5aktlj9kj03g0qxwkt9ucvutfwr27p622pcpy5nq6t7j02cxpn32x9ur8dukq2s9u5q5ggqg09vfue9zplpe2cxhaun8dapzsa83al2n0qgpypj5h9kz6uqnc9cq9sgvjjsyve8zud27hu93xjmjz8h2qy858yphsg0ckfv402q4hfu8d63mdqp76wvsj7f4d84jfqnxyphfv62vep6fla63cvhfln2e9c80qzwlc9hdhpjhc3g5aa0y8attqhxcynhrakr79yxw4g9h9z7vsnmpqg9uze2j63kcrw3nzmvafy7fwah7csmar0rh5k6cskf8vzmndfm33ukv5ccwae24nvfgfagx3vqngcrvalznpvvtrqzlsq6t9vakktn63qevskrqsqx0vf523ermzcsdfuyngxux5kyn2p7f768k74hq602y6wjj22zd9rsuw4u8dp2sv99d2t5w7kxhswdq27xwjfhdhlycjjs9d456p0hjyuhwn589ent3ghg4spf9qclxgqs2gmuv30x5nfks69lk6kvh4vgckzkazagqy43hwy2tva0arrgx2eq0z9pht6d2p44g3xkts5psuqrz6k3fcexqcwt7czj7j4gt0q5l2h5fvvpvrzfpdmrt9m0hr590js2xh47rvvpu4s3jf2qll4gzzaxvfcgxk9vtdsz29zhynre3st2c0lm8qmqky9wcj9hk64uwplsc8kwvlm7ygvu8va768mu79ku2lffgafzhsmf2psmr3v6j4mhjkvzvre0gcnla3jhgtus3he6dhae4g5c92lgfk93dpsc5ynf5gwjerjv5s2sap9cs598qzznzj4xq44pyc24wlrxzfm8xewj0xtltj403gc68yezr653cfztca2k2hchsaqjzus8xgmnm3pch5zhgjwt20zc3l9rjzvnyhrzgtkspzwdrj8r6hrsklz2dk5pz33hkshgxp2wf76p632cs6h48yn9h9xmf3lgu3v5qyzszd22yk5rqrtcsfeandqwrcsegaz8z9ul4dnp4vmtt347j6wf30je39muk38tlgh95cr0lepgr5jykdkztdll93xlej52nv2xua9xqkqkg94xx57kwyvqeta3gecj0veutdvx5kkz4j3ugu6gp4jppk38rjh6nvvm52u4cwu3jym45hcfzg968dy354v00tr3qwmxwpmspr6sxq0ugzns4wczaz2zsjv5qu95rvc60c4rujr66cuctzsqnx7ju3mj4ckr3ht5cx8ed2nzdfs52d0l7lyuhxsxq9usw0dcg9dqdzlj8yupcjf2zl693yxx3gp9w8qmkgy726gyw5wv3nt8n898jgwg674sscg2axr90r4hrsyxukjvuv3k4jevhqzksa8xshjh9se8wjg97dwqu5txh8f2k6xjdgtznkumrwmkvlzx90px5249vyz4q46jpww8fe3uzk7wqe6s6jmat4cc4wde2kysw9hx0nduklc6x03x20wqh5lz2nzkxec2dsw0z4s9kvx3qppfmzf8mrl9e66s7glxj370u9sw8du3ny0cm7hxnhukqvlvh3gw";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "rosegold";
      roles = [ "machine" ];
    };
    scheelite = {
      recipient = "age1pq1evteptqqv5zmw6hnj2mn8c4y2am8mqd8vn39k7ej4p8fwpz2t7ffy7cjktfkjlpxkjq6zsj2jtrcpr2cv00hetxr6pv75st3m2d3r6w83prrsftx4zu2tg56gkd293dmy8yv2qavtzt4ppcz7yusmwgveuqy2zhd6f0zkwmde92yjhlx0luxz7p22uf56es8szgc4th2z9mxj662z663el9nvrae4wu3y6ezrg5f2ppytxcvnz937gqxh4eqxnajwrqp46a3tqdy56d6w0t8wm662fhk5xjqx4svxwljrxk4xkmqh22cufj7ny2cy8dmgqwwtsep5vulga2ugmpmdpkv36vpvqeqjysuf93q37vp0jyqthelzmlsg794p54x3r9fzx0sqggwkkfvax2l0pf6vqx9mg3c3jcmqtwlfr9spcghn6yzegx398rpyw09x9h084y86wc9vp6tndhd5uhrv7wgvzmez8a6crmzvhxcezv2caw2ckjf3lnua4h95ud29v8ehyafeutkclxxa2n22e86j8xhyjmy9p5a83q8hw25wty4nqpg56fqz55u595z62pvnmq2g66eqp93ywav3guj8w968x47ck57qzg7ruww9snmvla9r5qcfg7elpjn96n9sa9m3ylgr9hwp0pzpqp7zvz742wzzryh0zfshd472cwl2xp6s92cpypzqu3cv2jctskuvxqnxtukmq29qv5xjnm8glqw6ty06y9zuv963legp0f64f8wwgj00mnhcvuu4yjwy0fruug2ckppjlffntjcejhmrytuyydps8q7jxr5dktc393th2fmxcnd8nxwvscxztcr26aj38g5wzeww44q7vkxdejhkrjus6ql2jpyu59sqy3nsa5jvmtvgvcmk6l6my447dme9hzndh6xv4fy0fmqtga6atfs86v3cqephguzrycragpjmm5ygtggjshrxjsr2qghh6rp6ldxw239fq0y4daqs35uhetzvyrpezzmvzv4j68n9ypaagqej2jzexxyg3mlq8rh6gw8wdtevjyfyd465uq5htrp4w940tzfdskqnelpstqf2setdwvmnkdfr86udyv4zdz5qmsdmy2wcfvdpngpj8nfjv0nch7c6savt4gmygqgrazykzgqequfv3sqxrqqfz5rp2ducq508zs4q9n42czyguc3gln2nvm7fr5mpq5l2wqy0t9n83hk58j79j8dryqf80pudunky7jsgd2qr3kagr9tf59j706jrvmjnf5vs9373yzz5yv062p2mvm4qnsrkx85jk2hjk9d3rjjtjhu3nt4dxxv5qz4e4c8ramh8whecu6sklj2ck3wdzswgt3mdg5z56zu22unqufvwmq045sehakxv5n52hc9cfjdepz63m2tg4xh8mfvy8n8r2xjuvtp43fcrc8y5mlqxz8tkjhzh4jsn7ahd4t8hsvun9hcceahkeenj9334zju3d3792k84drqn5veqtvmw4643xeqc0ddyw5n65n30rm9d9f3p8dkkp9zu2khgkptjg72jscq28zlhz3p0qgranrs48e5ep6r3l8gv7wu42glxdz4nnvv2xqg9p2antgtuqce9ppxcjguem6k8cmh4y3724myvk5edxpydfsrqr02sv6p5n9u96p5mp3g4l62ydfx3pzu0sxs4smhwd95smju5wxzzch7txnwjzuc4wm2z0txh4xrd8r0ceezvtqemdcpz25qemgqft6eqky54c46xxgen9p6jnw3c5au9djgnn9w9dggy5fkwu7gv7k33fpxuckr505rz0368ga9yyqygxcxphxnfccw2lj6hjvcp0eqaa3lagswsgqk7xl5uspq28xmhjawl0ykt3yzt0yk9tuwk6cxvl5ay4dmukp4spwqw8vcqux05znn73zh9u5ll3ck";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "scheelite";
      roles = [ "machine" ];
    };
    stibnite = {
      recipient = "age1pq1j9k8mdhf9xxvzdjaa99v7zz2qycupqavcyzttnh8543gd6gxjc2re6ycfhvnvk2rj3vpnf7ry8c6ynmkej780xlppspgtuntshahngtjzs5kyzv9jclan5cp48efmdzr3cnl5nzecly4mucr65gyhr0tw4lfwpnlng50gyvx8euv420gqltlep3u4zt7h5edrspck0s99z8qzj2732d8ggskdcjsle94rt9h2gjcu9u57a4l3w3gsfg9gn242f9sgve2cs4pqmp9aua9ge2rqcs33jm0pgyfljpj24zp2zc6ccr350yk039mfynee6733d0f00zfz78uwqt3r2n63cp42d5er8dthx7yemzuxps93dg8xgcwy09w7kezt735z8d24rf6nvq0jge2myl764szujgr7el4yk8aef85tsju8fpkqc4kgcljgafmclvpuc86xgzqcm2fp62h9r0wd2u3kpp28vjf5ldug3spftqngyu4x0z7upeuj894s9zjhmt628waksf5gc7gtgfqct6hsmnl2tf0cdee0rr6n83y202cranc9nzzw5t30xxvwf5t9je634q49vx5wqx3dtyxdqvkm6mhes64s0dny7g0tlpx9qxpu9mm0lxypy6vz2rfqnx0jjtp8pp4v360y7n3scsnhej9lagp8y8zrnuzetz0g20v0qdmwk9zmplvclslpwankq2sd7y8rn9408jucx0mvtnj56rlmfaw5vunwdrggps9yslgwqjr4akghzner6r9tq9pzvp2s9khfx3hcqnnjdqqhsfhezg493vruu2q8zrjnyq4zgker9vey960rpjwg2fylhpu8ekn9s4jhnp5mf2u8dc5xx2mzaf90q6d3vs5kzq0lg420hhmz86pp3p3n3vgwxkvre5q9qg8xj2c99v4mqxdrc4fcxq2hgj8szcmg9fmyjrwrzzqjdasncc3fz4awtwxww9g05x9lgev07mf0ymnnjxhke457g68mj55xnt5sfp4cpswa94ducyweedktmp249xwj9lzx66f26ey8r3tqksvzgrag2mq2zxnhv4tssdqt6stx8varzeddpyu5mr68xc6v0mv9ddg2gy83s0aq53qeswtwfn40gnqrqwm67l2klzk3u6sgp7pxxumqxns4wdvngfykjfeuvecfqgaztulsfsa7z44vvj4j7uf4wsaqzms6nzs45jcevctazaqtaen5kg4zjcdq7umkkkfj0a2hyk7cd3caqanyayvv29qf25kjthc2vljcvm9d4t4fap5mh2tv4y3yrw4azmmnkglyaktqz3vrlqdpd3kcvuaygnfv0fgdt84hdkxklx64p7tkzvcfm42q82h8dszgy0gqkvxdgaf5y7ye333k7a84pydt3yvkn9t6f69j86zwunx4dwhuevy2cmp2hu6dq94y49hgmdprf5dkzrlqvy3zacnpn678rjyuzsksk6un89t58ezp2zmygnem8xmqsf43ctn9m83r7gv2grq79wmwvt0p5gsg98vf3r4jnr9qqtqamy3p52pkq2cjw8hx0j27z8955q5vzzkfsq2fncmq4a2ty8ykpfhxhsz5na4g528xtqas94pu7tk57e2g7v3jmkuvndyyurgnfe6lacryvkfe5ftygf429jgjx6e72py725u9a8ar2hgvtzg5dqhp64gau8kvgn4q5v0wjhugft8wus2dx78ygwc5j5dyqxe3yac59au0c6npt7aw7s2wupjzjr4ejg4zwjcxvq4dx7jy952svm878u6m289fndvevq655md6zj0d2cuayw55szxy6x6ywy86j5ng3yr5pflywu566kkjpuxq5ldgs2y2ely5yjkr7xyeeuypxs972vssj54kh4p4xu8cq6e7rzqy63qcrlyfcdm7df3cnpq8zm98qwccrfs";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "stibnite";
      roles = [ "machine" ];
    };
  };

  flake.secretRotation.secrets =
    lib.listToAttrs (
      map
        (host: {
          name = "sops:${host}-age.key";
          value = {
            origin = "generated";
            place = "clan";
            procedure = "rekey-reader";
            class = "recipient-key";
            unlocks = [ host ];
          };
        })
        [
          "argentum"
          "cinnabar"
          "electrum"
          "galena"
          "magnetite"
          "pyrite"
          "rosegold"
          "scheelite"
          "stibnite"
        ]
    )
    # The earlier machine keys that are still held: each unlocks no reader, but
    # opens every revision of its machine's secrets that named it, so those
    # values stay due as held by a removed reader that is not destroyed. Every
    # revision of a stored key file is kept in git, so neither key of a
    # machine is destroyed while a revision holding it can be opened.
    // lib.concatMapAttrs (host: was: {
      "outside:reader-${host}-x25519" = {
        select = "The private half of ${host}'s classical machine key (${was.classical}), no longer in sops/secrets/${host}-age.key or in /var/lib/sops-nix/key.txt on ${host} but held in the earlier revisions of sops/secrets/${host}-age.key/secret, which their readers open, the fleet deployer's key among them; it opens every revision of ${host}'s secrets from before it left them";
        origin = "generated";
        place = "clan";
        procedure = "unrecorded";
        class = "recipient-key";
      };
      "outside:reader-${host}-replaced" = {
        select = "The private half of ${host}'s earlier post-quantum machine key (${was.postQuantum}), kept after the current one in sops/secrets/${host}-age.key and in /var/lib/sops-nix/key.txt on ${host}; the revisions of sops/secrets/${host}-age.key/secret until it was replaced are also encrypted to the fleet deployer's key, a file on cinnabar, whose disk cinnabar's hosting account can read, so whoever holds that key opens it, and through it every revision of ${host}'s secrets from before they left it, which are due for replacement as held there";
        origin = "generated";
        place = "clan";
        procedure = "unrecorded";
        class = "recipient-key";
      };
    }) earlier
    # stibnite's two earlier keys. Every revision of its stored key file is
    # kept in git, so neither is destroyed.
    // {
      "outside:reader-stibnite-x25519" = {
        select = "The private half of stibnite's classical machine key (age1uauytegqg9nn2w72s4te8l5n9azyngvwwyehhklcysd0ehaseaxqcxj08e), no longer in sops/secrets/stibnite-age.key or in /var/lib/sops-nix/key.txt on stibnite but held in the earlier revisions of sops/secrets/stibnite-age.key/secret, which their readers open; it opens every revision of stibnite's secrets from before it left them";
        origin = "generated";
        place = "clan";
        procedure = "unrecorded";
        class = "recipient-key";
      };
      "outside:reader-stibnite-replaced" = {
        select = "The private half of stibnite's earlier post-quantum machine key (age1pq1q0m2yxpke0yvzlmxjkwmkwkzf0utm9ftyl…), kept after the current one in sops/secrets/stibnite-age.key and in /var/lib/sops-nix/key.txt on stibnite; the revisions of sops/secrets/stibnite-age.key/secret from the re-encryption of every file to post-quantum readers until this key was replaced are also encrypted to crs58's home key on stibnite, a file in that account, so any process of that account opens it, and through it every revision of stibnite's secrets from before they left it, which are due for replacement as held there";
        origin = "generated";
        place = "clan";
        procedure = "unrecorded";
        class = "recipient-key";
      };
    };
}
