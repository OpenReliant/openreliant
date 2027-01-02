# Changelog

## [1.1.0-rc.10](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.9...v1.1.0-rc.10) (2027-01-02)


### Fixes

* co-op missions start, and every pilot sees the same mission ([#1753](https://github.com/OpenReliant/openreliant/issues/1753)) ([5a39390](https://github.com/OpenReliant/openreliant/commit/5a39390bccb93a37532276a89764a2f871626973))


### Performance

* wait for the display before reading the controls ([#1750](https://github.com/OpenReliant/openreliant/issues/1750)) ([13dc273](https://github.com/OpenReliant/openreliant/commit/13dc273467e237a9a734b1e8f8e7662101c4108a))

## [1.1.0-rc.9](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.8...v1.1.0-rc.9) (2026-12-06)


### Features

* a layout engine for the menus, laid out for 800x600 ([#1728](https://github.com/OpenReliant/openreliant/issues/1728)) ([c4b2087](https://github.com/OpenReliant/openreliant/commit/c4b208744a0a3508cd58e5a2cf678a5a3c4c2f94))
* every menu screen on one toolkit, with pages, records and named text ([#1731](https://github.com/OpenReliant/openreliant/issues/1731)) ([d9f419a](https://github.com/OpenReliant/openreliant/commit/d9f419aa60253bc2618fd5b5695a220570257e4c)), closes [#1722](https://github.com/OpenReliant/openreliant/issues/1722) [#1726](https://github.com/OpenReliant/openreliant/issues/1726) [#1727](https://github.com/OpenReliant/openreliant/issues/1727) [#1730](https://github.com/OpenReliant/openreliant/issues/1730)
* pages of options, widgets and a skin in the menus' toolkit ([#1729](https://github.com/OpenReliant/openreliant/issues/1729)) ([2889716](https://github.com/OpenReliant/openreliant/commit/288971638a7e7e04e001428f42f0a502851aa95d))


### Fixes

* close the rooms and the pod when the game quits during a pod mission ([#1714](https://github.com/OpenReliant/openreliant/issues/1714)) ([ce854de](https://github.com/OpenReliant/openreliant/commit/ce854dec6f34d51af528f9565b82c8315405161b)), closes [#1713](https://github.com/OpenReliant/openreliant/issues/1713)
* co-op clients fly launch motions and hold launching ships as the host does ([#1707](https://github.com/OpenReliant/openreliant/issues/1707)) ([165b145](https://github.com/OpenReliant/openreliant/commit/165b145bdc5be0c459188ce7e6bb5b11cf895b40)), closes [#1705](https://github.com/OpenReliant/openreliant/issues/1705)
* co-op clients hold each mission object's state, so damage and the wing show ([#1702](https://github.com/OpenReliant/openreliant/issues/1702)) ([969453e](https://github.com/OpenReliant/openreliant/commit/969453eef52bf0bdc452e92b6ff4b7e2dad764a7))
* co-op clients show the objects' explosions, ejects, cloaks and parts breaking off ([#1708](https://github.com/OpenReliant/openreliant/issues/1708)) ([e6e2c29](https://github.com/OpenReliant/openreliant/commit/e6e2c297d37cfdc85d6f1deb0d637b1c9cfb5933)), closes [#1699](https://github.com/OpenReliant/openreliant/issues/1699)
* the full COMMS window in network games, and the wing in the host's order ([#1712](https://github.com/OpenReliant/openreliant/issues/1712)) ([acb814a](https://github.com/OpenReliant/openreliant/commit/acb814a8cc61c80f78d3d1202e8e15cb2089ee28))


### Performance

* co-op clients fly mission objects to the present, and the host sends them only when they drift ([#1706](https://github.com/OpenReliant/openreliant/issues/1706)) ([de86758](https://github.com/OpenReliant/openreliant/commit/de867589819319c37ae56bbced08657c07a49cb7))


### Documentation

* add a code of conduct ([#1711](https://github.com/OpenReliant/openreliant/issues/1711)) ([a033dd1](https://github.com/OpenReliant/openreliant/commit/a033dd114c7fe59d510ff9e415bc3ffa284d601b))
* the original's network messages, and OpenReliant's messages named after them ([#1709](https://github.com/OpenReliant/openreliant/issues/1709)) ([428b096](https://github.com/OpenReliant/openreliant/commit/428b096058db24be033383914d0d1dddd11ea2ef))
* the README shows the PlayPorted badge ([#1710](https://github.com/OpenReliant/openreliant/issues/1710)) ([31eb9fb](https://github.com/OpenReliant/openreliant/commit/31eb9fbbafc79cfa6377e85f701d1ba8e231f37b))

## [1.1.0-rc.8](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.7...v1.1.0-rc.8) (2026-12-04)


### Features

* glows and highlights go past white in HDR ([#1679](https://github.com/OpenReliant/openreliant/issues/1679)) ([5e6435a](https://github.com/OpenReliant/openreliant/commit/5e6435af56af97f039ad1cb7b22244f414b74282)), closes [#1678](https://github.com/OpenReliant/openreliant/issues/1678)
* HDR highlights reach the display's peak, and the sun is brightest in its middle ([#1677](https://github.com/OpenReliant/openreliant/issues/1677)) ([cf6d618](https://github.com/OpenReliant/openreliant/commit/cf6d61870ae97e0b78b182893f5370c176bad8d8)), closes [#1676](https://github.com/OpenReliant/openreliant/issues/1676)
* screenshots of an HDR frame ease highlights toward white ([#1685](https://github.com/OpenReliant/openreliant/issues/1685)) ([931d0eb](https://github.com/OpenReliant/openreliant/commit/931d0eb89a2cd3809149522a25fde4a8227eacf9)), closes [#1661](https://github.com/OpenReliant/openreliant/issues/1661)
* subtitles for the movies, the briefings and Enriquez's scenes ([#1675](https://github.com/OpenReliant/openreliant/issues/1675)) ([6934460](https://github.com/OpenReliant/openreliant/commit/6934460410310f18392e79742877d58131b156ef)), closes [#1593](https://github.com/OpenReliant/openreliant/issues/1593)
* the game starts in full screen when Alt+Enter left it there ([#1683](https://github.com/OpenReliant/openreliant/issues/1683)) ([6a52271](https://github.com/OpenReliant/openreliant/commit/6a522717aff59c69994d07564972ab5fd9367e64)), closes [#1670](https://github.com/OpenReliant/openreliant/issues/1670)
* the mods screens show more rows and longer lines on a large window ([#1666](https://github.com/OpenReliant/openreliant/issues/1666)) ([5890a73](https://github.com/OpenReliant/openreliant/commit/5890a73f6b00135b4b5c704233e89b6f94aa3972)), closes [#1665](https://github.com/OpenReliant/openreliant/issues/1665)


### Fixes

* a client's shots end at a station's or a rock's hull and show the hit ([#1697](https://github.com/OpenReliant/openreliant/issues/1697)) ([9f7e12d](https://github.com/OpenReliant/openreliant/commit/9f7e12d164276b12e59ed325cc5928a874d31db2))
* a co-op crew has time to load the mission after the briefing ([#1695](https://github.com/OpenReliant/openreliant/issues/1695)) ([2d7149a](https://github.com/OpenReliant/openreliant/commit/2d7149a4ec12b31889fb05a52ee9a8aa9d6e8e85))
* a co-op mission's objects fly smoothly between the host's pages ([#1696](https://github.com/OpenReliant/openreliant/issues/1696)) ([069c574](https://github.com/OpenReliant/openreliant/commit/069c5743a67f453b8a86ad8a675b397d1d9ddb7a))
* a joined pilot's jump drive follows the player's rules and views ([#1688](https://github.com/OpenReliant/openreliant/issues/1688)) ([7cffc0f](https://github.com/OpenReliant/openreliant/commit/7cffc0f5dfaceac8e489dc6b6c7265996f12cacd)), closes [#1687](https://github.com/OpenReliant/openreliant/issues/1687)
* a joined pilot's warp and gate jump follow the player's rules and views ([#1686](https://github.com/OpenReliant/openreliant/issues/1686)) ([decb993](https://github.com/OpenReliant/openreliant/commit/decb99394941f9a55a4b20b28bdb0b74eaad4543)), closes [#1646](https://github.com/OpenReliant/openreliant/issues/1646)
* other pilots see the escort marker where a script placed it ([#1684](https://github.com/OpenReliant/openreliant/issues/1684)) ([2223c79](https://github.com/OpenReliant/openreliant/commit/2223c790485c979eac93c6eed6b712c916764389)), closes [#1582](https://github.com/OpenReliant/openreliant/issues/1582)
* the host applies four more of the player's rules to every pilot ([#1694](https://github.com/OpenReliant/openreliant/issues/1694)) ([25bcb5c](https://github.com/OpenReliant/openreliant/commit/25bcb5c4c5e5281c26cfee3b170909e1d5fbae55)), closes [#955](https://github.com/OpenReliant/openreliant/issues/955)
* the mission clock starts at 0:00 after a restart ([#1671](https://github.com/OpenReliant/openreliant/issues/1671)) ([7298c78](https://github.com/OpenReliant/openreliant/commit/7298c78fcdd7e905ace0b6d9b35e19897a45fd05)), closes [#1669](https://github.com/OpenReliant/openreliant/issues/1669)
* the mods screens show a manifest's accented letters ([#1674](https://github.com/OpenReliant/openreliant/issues/1674)) ([94a567e](https://github.com/OpenReliant/openreliant/commit/94a567e35ca8adf8eba0636fc95e60e47acaf0ef)), closes [#1673](https://github.com/OpenReliant/openreliant/issues/1673)
* the Shadow stays cloaked, knocks flare shields on clients, and the Nova arc refills ([#1698](https://github.com/OpenReliant/openreliant/issues/1698)) ([7f70de6](https://github.com/OpenReliant/openreliant/commit/7f70de6f5a237f0e069cd3f5565c22b0bd555c19))


### Documentation

* add an AI disclosure to the README ([#1691](https://github.com/OpenReliant/openreliant/issues/1691)) ([db141f1](https://github.com/OpenReliant/openreliant/commit/db141f1dcc1f7f31bbf81b4d64df7b3bbb98df77))
* pull requests that change what players see include screenshots ([#1681](https://github.com/OpenReliant/openreliant/issues/1681)) ([36188f8](https://github.com/OpenReliant/openreliant/commit/36188f8e1fcab463aeabdef5785175b6e13066a8))
* rewrite the docs in plain English ([#1690](https://github.com/OpenReliant/openreliant/issues/1690)) ([ca36995](https://github.com/OpenReliant/openreliant/commit/ca36995094a53bca6f7326774b9e9135028fc781))
* the multiplayer screens' movies, left out by design ([#1693](https://github.com/OpenReliant/openreliant/issues/1693)) ([ec9161b](https://github.com/OpenReliant/openreliant/commit/ec9161b823874cb979b0f2cb09f2d3276ea3013e)), closes [#1689](https://github.com/OpenReliant/openreliant/issues/1689)

## [1.1.0-rc.7](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.6...v1.1.0-rc.7) (2026-12-02)


### Features

* HDR output, with highlights brighter than white on an HDR display ([#1662](https://github.com/OpenReliant/openreliant/issues/1662)) ([8a910c8](https://github.com/OpenReliant/openreliant/commit/8a910c8fccb1d4f136084b8fdf7c7c3d83976cb9)), closes [#1659](https://github.com/OpenReliant/openreliant/issues/1659)
* light shafts and the sun's glare, from a depth that post effects can read ([#1656](https://github.com/OpenReliant/openreliant/issues/1656)) ([1d1a7a4](https://github.com/OpenReliant/openreliant/commit/1d1a7a4360cce7ce9e9d705b34e33e2aa18530aa)), closes [#1650](https://github.com/OpenReliant/openreliant/issues/1650) [#633](https://github.com/OpenReliant/openreliant/issues/633)

## [1.1.0-rc.6](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.5...v1.1.0-rc.6) (2026-12-01)


### Features

* a joined pilot feels and hears what happens to their ship ([#1639](https://github.com/OpenReliant/openreliant/issues/1639)) ([3bbac24](https://github.com/OpenReliant/openreliant/commit/3bbac2459ffa79044e7d12001d4d1cb7aa4cdebb)), closes [#1619](https://github.com/OpenReliant/openreliant/issues/1619)
* joined pilots see gate tunnels, warp tunnels, the worm ride and Ripper beams ([#1647](https://github.com/OpenReliant/openreliant/issues/1647)) ([ee133a2](https://github.com/OpenReliant/openreliant/commit/ee133a20cf2d84dda61cc487ef32dceea8ae7a1e)), closes [#1634](https://github.com/OpenReliant/openreliant/issues/1634)


### Fixes

* a cloaked fighter goes see-through and shimmers in network games ([#1613](https://github.com/OpenReliant/openreliant/issues/1613)) ([ede0e93](https://github.com/OpenReliant/openreliant/commit/ede0e931e27a0479a64605b790d0567b3380a461)), closes [#1608](https://github.com/OpenReliant/openreliant/issues/1608)
* a co-op crew is no longer stuck on an empty mission or one idle pilot ([#1648](https://github.com/OpenReliant/openreliant/issues/1648)) ([74e737b](https://github.com/OpenReliant/openreliant/commit/74e737b1fbd56510752014812b83ebb5ee4e3999))
* a dedicated server's lobby relays chat and takes every pilot's Ready ([#1606](https://github.com/OpenReliant/openreliant/issues/1606)) ([23bdf64](https://github.com/OpenReliant/openreliant/commit/23bdf64744b516846b83a84487b3569ece8bda78))
* a joystick button that stays down no longer locks the key binding screen ([#1599](https://github.com/OpenReliant/openreliant/issues/1599)) ([e825705](https://github.com/OpenReliant/openreliant/commit/e82570516cea6a864e7756463eda10c486e1a837)), closes [#1598](https://github.com/OpenReliant/openreliant/issues/1598)
* a missing arena objective no longer stops the host ([#1616](https://github.com/OpenReliant/openreliant/issues/1616)) ([e20c87a](https://github.com/OpenReliant/openreliant/commit/e20c87ae6c14fd96a1ed9a1c67a7f1f39b85a174)), closes [#1615](https://github.com/OpenReliant/openreliant/issues/1615)
* a network flight sets up and draws what single player does ([#1633](https://github.com/OpenReliant/openreliant/issues/1633)) ([2f1e8aa](https://github.com/OpenReliant/openreliant/commit/2f1e8aa4ee0bada7038706d8edeec8d6e7899af6)), closes [#1622](https://github.com/OpenReliant/openreliant/issues/1622) [#1623](https://github.com/OpenReliant/openreliant/issues/1623)
* a pilot's gun, missile and device keys act once on the host ([#1612](https://github.com/OpenReliant/openreliant/issues/1612)) ([298de0c](https://github.com/OpenReliant/openreliant/commit/298de0c03d4d9bbfdb5c4d8f3164e2f751f6d66f)), closes [#1610](https://github.com/OpenReliant/openreliant/issues/1610)
* a view the pilot picks stays up in network games ([#1630](https://github.com/OpenReliant/openreliant/issues/1630)) ([4e1914f](https://github.com/OpenReliant/openreliant/commit/4e1914fd7d05ae81173a51556e476e9d8f14c3be)), closes [#1629](https://github.com/OpenReliant/openreliant/issues/1629)
* co-op pilots have time to load the briefing ([#1617](https://github.com/OpenReliant/openreliant/issues/1617)) ([6c08c39](https://github.com/OpenReliant/openreliant/commit/6c08c39b03b441ee2a856095d72d574dfb43a9fb)), closes [#1607](https://github.com/OpenReliant/openreliant/issues/1607)
* nothing harms an arena's beacons or the comms relay ([#1640](https://github.com/OpenReliant/openreliant/issues/1640)) ([eace86a](https://github.com/OpenReliant/openreliant/commit/eace86a7a4b6e1ed3cf8d943772e45044bbb771d)), closes [#1618](https://github.com/OpenReliant/openreliant/issues/1618)
* Nuclear Threat has its power-ups, and the repair power-up works as the original's ([#1641](https://github.com/OpenReliant/openreliant/issues/1641)) ([4f73911](https://github.com/OpenReliant/openreliant/commit/4f739115fa64553983accfd4b6acc00474e0ce01))
* other pilots' ships no longer stutter and jump for a pilot with a high ping ([#1644](https://github.com/OpenReliant/openreliant/issues/1644)) ([ad61104](https://github.com/OpenReliant/openreliant/commit/ad61104344d7371ec7414a9f34de9144ea010e19)), closes [#1643](https://github.com/OpenReliant/openreliant/issues/1643)
* pilots fly through beacons and the comms relay without destroying them ([#1603](https://github.com/OpenReliant/openreliant/issues/1603)) ([68db3da](https://github.com/OpenReliant/openreliant/commit/68db3da464cebcce512895119b6d19ea25058af1))
* restore the once-only key presses and device state, and rumble in network games ([#1620](https://github.com/OpenReliant/openreliant/issues/1620)) ([dfad510](https://github.com/OpenReliant/openreliant/commit/dfad5109dcab818c993d8d484ebb755b004ef834))
* the lobby's lower scroll arrow stays visible while the upper one is lit ([#1642](https://github.com/OpenReliant/openreliant/issues/1642)) ([fd6905c](https://github.com/OpenReliant/openreliant/commit/fd6905ccc664d49c8b2b0d1d6a862e9df7fbf1d6))
* the Shadow's kill message names both pilots ([#1611](https://github.com/OpenReliant/openreliant/issues/1611)) ([19b3648](https://github.com/OpenReliant/openreliant/commit/19b3648c813363118da8a4b11c41f0f2953ae5c3)), closes [#1609](https://github.com/OpenReliant/openreliant/issues/1609)


### Documentation

* the README shows the Recompendium, GamerBrowser and Trendshift badges ([#1645](https://github.com/OpenReliant/openreliant/issues/1645)) ([a3d273e](https://github.com/OpenReliant/openreliant/commit/a3d273ed3c2df2413528489d1e81c6556a5e6b5e))

## [1.1.0-rc.5](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.4...v1.1.0-rc.5) (2026-11-30)


### Features

* a mod translates the game's text with plain text files ([#1591](https://github.com/OpenReliant/openreliant/issues/1591)) ([deac6ab](https://github.com/OpenReliant/openreliant/commit/deac6abac42283049ffbff7ee8878b087df34612)), closes [#1586](https://github.com/OpenReliant/openreliant/issues/1586) [#1590](https://github.com/OpenReliant/openreliant/issues/1590)
* a mod's display reads the radio's subtitle ([#1595](https://github.com/OpenReliant/openreliant/issues/1595)) ([80512cb](https://github.com/OpenReliant/openreliant/commit/80512cba887ff2290d6aa7697a0219224beb3ea0)), closes [#1594](https://github.com/OpenReliant/openreliant/issues/1594)
* radio lines show subtitles from a mod's text ([#1592](https://github.com/OpenReliant/openreliant/issues/1592)) ([4633a37](https://github.com/OpenReliant/openreliant/commit/4633a37adf66c7e1bf6d9dbb6da8df5849a32326)), closes [#1587](https://github.com/OpenReliant/openreliant/issues/1587)
* sltool exports the game's text and the names of its speech lines ([#1588](https://github.com/OpenReliant/openreliant/issues/1588)) ([eab79f6](https://github.com/OpenReliant/openreliant/commit/eab79f6c323cef4267e73bd9cd03c000098a6e06)), closes [#1585](https://github.com/OpenReliant/openreliant/issues/1585)


### Documentation

* a how-to for translators, without programming ([#1597](https://github.com/OpenReliant/openreliant/issues/1597)) ([14c6a68](https://github.com/OpenReliant/openreliant/commit/14c6a686fc52e47bb82f72d8e937516ea1a7f6f7)), closes [#1596](https://github.com/OpenReliant/openreliant/issues/1596)

## [1.1.0-rc.4](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.3...v1.1.0-rc.4) (2026-11-30)


### Features

* a land order aimed at a component of the Reliant or the Yamato starts at once ([#1572](https://github.com/OpenReliant/openreliant/issues/1572)) ([35debaa](https://github.com/OpenReliant/openreliant/commit/35debaa2df29f599a7de2a72ac51c3aa9f7bd339))
* fly a co-op campaign at the host's difficulty ([#1576](https://github.com/OpenReliant/openreliant/issues/1576)) ([05593d8](https://github.com/OpenReliant/openreliant/commit/05593d8c4783427af7a55f5c2778731f658d9283)), closes [#1575](https://github.com/OpenReliant/openreliant/issues/1575)
* mods can fit blind fire and spectral shields to any ship type ([#1571](https://github.com/OpenReliant/openreliant/issues/1571)) ([b26897e](https://github.com/OpenReliant/openreliant/commit/b26897e6e07337d7da31985c1cb24f182c0277ec)), closes [#1580](https://github.com/OpenReliant/openreliant/issues/1580)
* scripts can put the escort marker at a point near an object ([#1573](https://github.com/OpenReliant/openreliant/issues/1573)) ([04f79d9](https://github.com/OpenReliant/openreliant/commit/04f79d9fd1627d00d5a98cb2741c1b02f366f6ed)), closes [#1581](https://github.com/OpenReliant/openreliant/issues/1581)


### Fixes

* keep a slow client and a slow host in step, and send a view too large for a datagram ([#1578](https://github.com/OpenReliant/openreliant/issues/1578)) ([9357036](https://github.com/OpenReliant/openreliant/commit/9357036cc59e2ad0dbe9f6e68b6df4e590b7d17c)), closes [#1577](https://github.com/OpenReliant/openreliant/issues/1577)
* send the scenery and the pages with the flight views, and round the host's floats safely ([#1584](https://github.com/OpenReliant/openreliant/issues/1584)) ([1ccf789](https://github.com/OpenReliant/openreliant/commit/1ccf7898e9c4499c7315d1bf3452a5713cab72e4)), closes [#1583](https://github.com/OpenReliant/openreliant/issues/1583)

## [1.1.0-rc.3](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.2...v1.1.0-rc.3) (2026-11-25)


### Features

* mods can change how many of each missile the loadout allows ([#1556](https://github.com/OpenReliant/openreliant/issues/1556)) ([fa97212](https://github.com/OpenReliant/openreliant/commit/fa97212ecb485040aa1349db3e78292963b092b2)), closes [#1555](https://github.com/OpenReliant/openreliant/issues/1555)
* play the Spanish and Slovak fan translations ([#1561](https://github.com/OpenReliant/openreliant/issues/1561)) ([1c279c0](https://github.com/OpenReliant/openreliant/commit/1c279c01c7c63af788c3b8293b993e0d27749865)), closes [#1560](https://github.com/OpenReliant/openreliant/issues/1560)
* scripts bring one component of a cloaked ship out of its cloak ([#1567](https://github.com/OpenReliant/openreliant/issues/1567)) ([c533b57](https://github.com/OpenReliant/openreliant/commit/c533b5760eed4e211f55deeaa981c02669f938bb)), closes [#1566](https://github.com/OpenReliant/openreliant/issues/1566)
* ship types list the parts that cloak, and the Kafelnikof's go see-through ([#1564](https://github.com/OpenReliant/openreliant/issues/1564)) ([00e2c7a](https://github.com/OpenReliant/openreliant/commit/00e2c7a764cf0ec2674e90c099eb609b8b6e908a)), closes [#1563](https://github.com/OpenReliant/openreliant/issues/1563) [#1565](https://github.com/OpenReliant/openreliant/issues/1565)


### Fixes

* the small target form shows a component out of its ship's cloak ([#1569](https://github.com/OpenReliant/openreliant/issues/1569)) ([a2e02e3](https://github.com/OpenReliant/openreliant/commit/a2e02e3d781a90f8d27f8bcca3ff865285b08d24)), closes [#1568](https://github.com/OpenReliant/openreliant/issues/1568)

## [1.1.0-rc.2](https://github.com/OpenReliant/openreliant/compare/v1.1.0-rc.1...v1.1.0-rc.2) (2026-11-23)


### Features

* play and install the Russian release ([#1550](https://github.com/OpenReliant/openreliant/issues/1550)) ([caabf7a](https://github.com/OpenReliant/openreliant/commit/caabf7a71ceb084715babd9023b0ad0aea85615c)), closes [#1347](https://github.com/OpenReliant/openreliant/issues/1347) [#1549](https://github.com/OpenReliant/openreliant/issues/1549)
* say that a dedicated server waits for pilots ([#1558](https://github.com/OpenReliant/openreliant/issues/1558)) ([6f7aed3](https://github.com/OpenReliant/openreliant/commit/6f7aed3d7f6f4327df3c3c28bde2adc3bc1009c9)), closes [#1509](https://github.com/OpenReliant/openreliant/issues/1509)


### Fixes

* act on a joined pilot's key press once, and send the ECM and shield state back ([#1557](https://github.com/OpenReliant/openreliant/issues/1557)) ([d2fb4d3](https://github.com/OpenReliant/openreliant/commit/d2fb4d3bc2f18add6d92d7e5eae494a27c7d023c))
* don't draw a joined pilot's own ship around the cockpit ([#1553](https://github.com/OpenReliant/openreliant/issues/1553)) ([bad4d2b](https://github.com/OpenReliant/openreliant/commit/bad4d2b78c55a06850fd89ea27990e6702711f66))
* follow the original's network rules for JumpedIn, the ion tower, own mines and avoidance ([#1551](https://github.com/OpenReliant/openreliant/issues/1551)) ([32a8dd1](https://github.com/OpenReliant/openreliant/commit/32a8dd126fa1a2e17fcb14c3c57701dbcbd23960)), closes [#1541](https://github.com/OpenReliant/openreliant/issues/1541)
* keep high-resolution texture mods from running the computer out of memory ([#1548](https://github.com/OpenReliant/openreliant/issues/1548)) ([8bc8cd9](https://github.com/OpenReliant/openreliant/commit/8bc8cd9475552dbbfdc6bf818a4c098cac7de76e))
* send a joined pilot's ECM, cloak and spectral shield keys to the host ([#1554](https://github.com/OpenReliant/openreliant/issues/1554)) ([e5506ce](https://github.com/OpenReliant/openreliant/commit/e5506ce1b371bea54f1f237bcc73fbe9a8cffff0))
* show damaged ships' smoke to pilots who joined a network game ([#1552](https://github.com/OpenReliant/openreliant/issues/1552)) ([4098a9e](https://github.com/OpenReliant/openreliant/commit/4098a9e04a25f9d74cf213fe3fd282900705a461))
* stop the loadout taking gigabytes of memory with 4K ship mods ([#1546](https://github.com/OpenReliant/openreliant/issues/1546)) ([d5bc2c0](https://github.com/OpenReliant/openreliant/commit/d5bc2c0990c30daa24a09027c71b463062e2c104))


### Documentation

* `docs/formats/russian-release.md`. ([caabf7a](https://github.com/OpenReliant/openreliant/commit/caabf7a71ceb084715babd9023b0ad0aea85615c))

## [1.1.0-rc.1](https://github.com/OpenReliant/openreliant/compare/v1.0.1...v1.1.0-rc.1) (2026-11-22)


### Features

* add host-relayed multiplayer chat ([#1465](https://github.com/OpenReliant/openreliant/issues/1465)) ([4cbfc21](https://github.com/OpenReliant/openreliant/commit/4cbfc215e41ff24db9a20a0e86ebf39bc58267c0))
* add the multiplayer pause screen ([#1466](https://github.com/OpenReliant/openreliant/issues/1466)) ([5713ee9](https://github.com/OpenReliant/openreliant/commit/5713ee9570f1491f295036d29b4c6f22afff6be1)), closes [#211](https://github.com/OpenReliant/openreliant/issues/211)
* advertise and browse public multiplayer servers ([#1498](https://github.com/OpenReliant/openreliant/issues/1498)) ([f15461a](https://github.com/OpenReliant/openreliant/commit/f15461a2b58546a5c0b17d8d472f58b9735e3a66))
* apply the original Uber blast rules in host arenas ([#1415](https://github.com/OpenReliant/openreliant/issues/1415)) ([347e5dd](https://github.com/OpenReliant/openreliant/commit/347e5ddecb494f65ca105af7255b99384bc3c13c)), closes [#1412](https://github.com/OpenReliant/openreliant/issues/1412)
* credit co-op kills to the pilot who dealt the damage ([#1399](https://github.com/OpenReliant/openreliant/issues/1399)) ([5c32bd2](https://github.com/OpenReliant/openreliant/commit/5c32bd248c37b6dd1d4c050fe52c579fb213c931)), closes [#1397](https://github.com/OpenReliant/openreliant/issues/1397)
* draw the original rings around random arena power-ups ([#1425](https://github.com/OpenReliant/openreliant/issues/1425)) ([43dbadb](https://github.com/OpenReliant/openreliant/commit/43dbadb4064e33452e522100ce02460b8c245819)), closes [#1424](https://github.com/OpenReliant/openreliant/issues/1424)
* expose participant identity to mission scripts ([#1409](https://github.com/OpenReliant/openreliant/issues/1409)) ([118b803](https://github.com/OpenReliant/openreliant/commit/118b803d99189037dc090b11acf9147fd4bdcbde)), closes [#1380](https://github.com/OpenReliant/openreliant/issues/1380)
* finish the deathmatch round and lobby cycle ([#1494](https://github.com/OpenReliant/openreliant/issues/1494)) ([595a1ca](https://github.com/OpenReliant/openreliant/commit/595a1ca75ae95402fb7b9b066a5beada185e3122))
* finish the retail co-op campaign cinematics ([#1492](https://github.com/OpenReliant/openreliant/issues/1492)) ([d0f7456](https://github.com/OpenReliant/openreliant/commit/d0f745618cceff2d8661777bb0ef5be3c8281977)), closes [#1489](https://github.com/OpenReliant/openreliant/issues/1489)
* fly a multiplayer pilot's presses at the step they were made ([#1522](https://github.com/OpenReliant/openreliant/issues/1522)) ([61f21e3](https://github.com/OpenReliant/openreliant/commit/61f21e35c7a573eccdab80d728ed3cf2cb6c2afc))
* fly multiplayer ships with the normal flight controls ([#1454](https://github.com/OpenReliant/openreliant/issues/1454)) ([75e3cd0](https://github.com/OpenReliant/openreliant/commit/75e3cd0d28db08a727b0d05eef681790a5e6e72b))
* host a LAN game from the multiplayer lobby ([#1455](https://github.com/OpenReliant/openreliant/issues/1455)) ([2668d06](https://github.com/OpenReliant/openreliant/commit/2668d069a6bdedfafbcc01f29139008d559c3df1))
* host arena missile and countermeasure combat ([#1459](https://github.com/OpenReliant/openreliant/issues/1459)) ([724305d](https://github.com/OpenReliant/openreliant/commit/724305de4aa64a98529760fb1b8d6b4d8338e417))
* host Asteroid Field and show arena standings ([#1458](https://github.com/OpenReliant/openreliant/issues/1458)) ([c8f9dc0](https://github.com/OpenReliant/openreliant/commit/c8f9dc0dfc907f2cce7fad293fb17d39804d3352))
* host primary gun combat in Nuclear Threat ([#1457](https://github.com/OpenReliant/openreliant/issues/1457)) ([82b5f90](https://github.com/OpenReliant/openreliant/commit/82b5f903f3b3be45f8965166b1f948a0653dd051))
* host the original Asteroid Field power-ups ([#1462](https://github.com/OpenReliant/openreliant/issues/1462)) ([c2038db](https://github.com/OpenReliant/openreliant/commit/c2038db3ecd0e2121271c32917e1912c9dd7cc4c))
* host the stock Dark Reign arena ([#1468](https://github.com/OpenReliant/openreliant/issues/1468)) ([b92c68d](https://github.com/OpenReliant/openreliant/commit/b92c68d7d7f4cb4a794fe8a38fc52c19795b37f6)), closes [#1467](https://github.com/OpenReliant/openreliant/issues/1467)
* host the stock Hunt the Shadow arena ([#1473](https://github.com/OpenReliant/openreliant/issues/1473)) ([8c06554](https://github.com/OpenReliant/openreliant/commit/8c06554a1f1982a382d1610a3c68de02532fa0f3)), closes [#1471](https://github.com/OpenReliant/openreliant/issues/1471)
* host the stock Nuclear Threat mission ([#1456](https://github.com/OpenReliant/openreliant/issues/1456)) ([92e7408](https://github.com/OpenReliant/openreliant/commit/92e74081587f9271b18ebbd6cd050c5e200f00e0)), closes [#554](https://github.com/OpenReliant/openreliant/issues/554) [#1416](https://github.com/OpenReliant/openreliant/issues/1416)
* host the stock Tag Bomb arena ([#1470](https://github.com/OpenReliant/openreliant/issues/1470)) ([beb6c18](https://github.com/OpenReliant/openreliant/commit/beb6c18bfb9030c70ae50d717f76e033f8ef4f98)), closes [#1469](https://github.com/OpenReliant/openreliant/issues/1469)
* host the stock Vampires arena ([#1475](https://github.com/OpenReliant/openreliant/issues/1475)) ([d2afab8](https://github.com/OpenReliant/openreliant/commit/d2afab8243943dbc6f73be2803a9a194684cf474)), closes [#1474](https://github.com/OpenReliant/openreliant/issues/1474)
* join dedicated arenas from the multiplayer browser ([#1452](https://github.com/OpenReliant/openreliant/issues/1452)) ([8012a99](https://github.com/OpenReliant/openreliant/commit/8012a99bde1cbed06ad2b0a4c82feca765b6c7e6))
* join headless games by IP or invite ([#1451](https://github.com/OpenReliant/openreliant/issues/1451)) ([4333f5f](https://github.com/OpenReliant/openreliant/commit/4333f5f27e2c408984966748fbd6cfd3edb1e9b8))
* link to Discord from the website ([#1482](https://github.com/OpenReliant/openreliant/issues/1482)) ([46275bd](https://github.com/OpenReliant/openreliant/commit/46275bd8cca10653aa7783c1a684cd20c73e4904))
* list LAN games in the multiplayer browser ([#1508](https://github.com/OpenReliant/openreliant/issues/1508)) ([01df684](https://github.com/OpenReliant/openreliant/commit/01df684954933f3c03fd7eaa29c369d9e6e8b787)), closes [#1506](https://github.com/OpenReliant/openreliant/issues/1506)
* match the stock arena rules and HUD ([#1463](https://github.com/OpenReliant/openreliant/issues/1463)) ([11b4bd5](https://github.com/OpenReliant/openreliant/commit/11b4bd5a0198beccb7f171a9d29d6423b6cdfa91)), closes [#1461](https://github.com/OpenReliant/openreliant/issues/1461)
* play together across home networks with an invite, no port forwarding ([#1543](https://github.com/OpenReliant/openreliant/issues/1543)) ([64b160f](https://github.com/OpenReliant/openreliant/commit/64b160f81c9520afe15266fde18fee520afc4b4c)), closes [#363](https://github.com/OpenReliant/openreliant/issues/363)
* port the original's remaining multiplayer gameplay rules ([#1518](https://github.com/OpenReliant/openreliant/issues/1518)) ([9e301d0](https://github.com/OpenReliant/openreliant/commit/9e301d0c065808f84b1e2df051f75c9acbda0420)), closes [#1510](https://github.com/OpenReliant/openreliant/issues/1510) [#1511](https://github.com/OpenReliant/openreliant/issues/1511) [#1512](https://github.com/OpenReliant/openreliant/issues/1512) [#1513](https://github.com/OpenReliant/openreliant/issues/1513) [#1514](https://github.com/OpenReliant/openreliant/issues/1514) [#1515](https://github.com/OpenReliant/openreliant/issues/1515) [#1516](https://github.com/OpenReliant/openreliant/issues/1516) [#1517](https://github.com/OpenReliant/openreliant/issues/1517)
* resolve co-op friendly-fire recalls on the host ([#1402](https://github.com/OpenReliant/openreliant/issues/1402)) ([e11daa1](https://github.com/OpenReliant/openreliant/commit/e11daa1efa7f56e07f65f6f7b57073c7db39b8c3)), closes [#1395](https://github.com/OpenReliant/openreliant/issues/1395)
* restore co-op endings and campaign movies ([#1490](https://github.com/OpenReliant/openreliant/issues/1490)) ([992d71c](https://github.com/OpenReliant/openreliant/commit/992d71caf7f916297593526c073255a950498ddf)), closes [#1483](https://github.com/OpenReliant/openreliant/issues/1483) [#1401](https://github.com/OpenReliant/openreliant/issues/1401)
* restore retail multiplayer setup controls ([#1495](https://github.com/OpenReliant/openreliant/issues/1495)) ([ccd81a8](https://github.com/OpenReliant/openreliant/commit/ccd81a80ba0811187de43a785f716299f08b5707)), closes [#404](https://github.com/OpenReliant/openreliant/issues/404) [#813](https://github.com/OpenReliant/openreliant/issues/813)
* restore the retail multiplayer setup screens ([#1487](https://github.com/OpenReliant/openreliant/issues/1487)) ([8621376](https://github.com/OpenReliant/openreliant/commit/862137620516805cef402456a47e7bb206e9a832))
* run authenticated direct-IP sessions in OpenReliant ([#1446](https://github.com/OpenReliant/openreliant/issues/1446)) ([083a37c](https://github.com/OpenReliant/openreliant/commit/083a37c9354f2409470f08b431ae68944c930e89))
* run dedicated deathmatch rounds with optional metrics ([#1496](https://github.com/OpenReliant/openreliant/issues/1496)) ([8301f93](https://github.com/OpenReliant/openreliant/commit/8301f9394d11d88240bef206556cad36859e97bd))
* run Six Beacons on the arena host ([#1417](https://github.com/OpenReliant/openreliant/issues/1417)) ([1ac5850](https://github.com/OpenReliant/openreliant/commit/1ac58509caae8bee0667886ca00941a3e68d6d09)), closes [#1414](https://github.com/OpenReliant/openreliant/issues/1414)
* run the single-player simulation on multiplayer clients ([#1502](https://github.com/OpenReliant/openreliant/issues/1502)) ([2e189c4](https://github.com/OpenReliant/openreliant/commit/2e189c415b849394e1748e5f61fb69948a63ae20))
* save and resume co-op campaigns ([#1488](https://github.com/OpenReliant/openreliant/issues/1488)) ([5351cd9](https://github.com/OpenReliant/openreliant/commit/5351cd9099360c11af98e303d750bb1156d8d20c)), closes [#475](https://github.com/OpenReliant/openreliant/issues/475) [#804](https://github.com/OpenReliant/openreliant/issues/804)
* score arena kills and deaths on the host ([#1413](https://github.com/OpenReliant/openreliant/issues/1413)) ([d3af3d0](https://github.com/OpenReliant/openreliant/commit/d3af3d06b2a5f637edb62943ffbff7df36a8d356)), closes [#1398](https://github.com/OpenReliant/openreliant/issues/1398)
* send other pilots' velocity and turn rates exactly ([#1524](https://github.com/OpenReliant/openreliant/issues/1524)) ([ba89587](https://github.com/OpenReliant/openreliant/commit/ba89587f921d22ce640594ac129049bd9ed86ce5))
* share the flight HUD with multiplayer clients ([#1453](https://github.com/OpenReliant/openreliant/issues/1453)) ([e1398ee](https://github.com/OpenReliant/openreliant/commit/e1398eec3740206bc92f5f6a83eaae9d68b4101a))
* show arena fighter breakup and pilot notices ([#1464](https://github.com/OpenReliant/openreliant/issues/1464)) ([5a2619b](https://github.com/OpenReliant/openreliant/commit/5a2619b3ac3ddf0342d623ea4e4e273edfc6af7d)), closes [#1460](https://github.com/OpenReliant/openreliant/issues/1460) [#1442](https://github.com/OpenReliant/openreliant/issues/1442)
* show beacon counts beside targeted pilots ([#1419](https://github.com/OpenReliant/openreliant/issues/1419)) ([93b546e](https://github.com/OpenReliant/openreliant/commit/93b546e71b8b464300c879a2113c030333d718f2)), closes [#1418](https://github.com/OpenReliant/openreliant/issues/1418)
* show local and target window counts in Six Beacons ([#1422](https://github.com/OpenReliant/openreliant/issues/1422)) ([c778a0a](https://github.com/OpenReliant/openreliant/commit/c778a0a152e194e7985db7d55e1f1f802306f4eb)), closes [#1420](https://github.com/OpenReliant/openreliant/issues/1420)
* show session pilot names on the target HUD ([#1423](https://github.com/OpenReliant/openreliant/issues/1423)) ([d73dcbf](https://github.com/OpenReliant/openreliant/commit/d73dcbfdef61506aef0a295a5d932603631e3924)), closes [#1421](https://github.com/OpenReliant/openreliant/issues/1421)
* start a headless Six Beacons host from server.ini ([#1450](https://github.com/OpenReliant/openreliant/issues/1450)) ([d791208](https://github.com/OpenReliant/openreliant/commit/d791208c5fa096f9270712d52c6d87073f6b98aa))
* step the simulation 50 times a second ([#1531](https://github.com/OpenReliant/openreliant/issues/1531)) ([4c5bb72](https://github.com/OpenReliant/openreliant/commit/4c5bb72c0a23897414d920b2ab04ff0efc8f3451)), closes [#1530](https://github.com/OpenReliant/openreliant/issues/1530)
* track arena teams for admitted pilots ([#1411](https://github.com/OpenReliant/openreliant/issues/1411)) ([34cdbaf](https://github.com/OpenReliant/openreliant/commit/34cdbaf890201f69510a7082b4fc0e42397cc96f)), closes [#1410](https://github.com/OpenReliant/openreliant/issues/1410)


### Fixes

* apply smart targeting for the pilot who fired ([#1444](https://github.com/OpenReliant/openreliant/issues/1444)) ([5f3b3e1](https://github.com/OpenReliant/openreliant/commit/5f3b3e1960a5afdd9e10c10edf43d053750c230c)), closes [#1434](https://github.com/OpenReliant/openreliant/issues/1434)
* bound incoming connections and handshake starts on probe hosts ([#1440](https://github.com/OpenReliant/openreliant/issues/1440)) ([bad19ba](https://github.com/OpenReliant/openreliant/commit/bad19ba108759a99946d3070eb71279cb32010bb)), closes [#1439](https://github.com/OpenReliant/openreliant/issues/1439)
* carry a spinning fighter's trail on clients and ease the respawn swoop ([#1503](https://github.com/OpenReliant/openreliant/issues/1503)) ([c1f5552](https://github.com/OpenReliant/openreliant/commit/c1f5552b03664e2d70f3ce9199b46e718f58bc36))
* **coop:** own scripted scanner state per pilot ([#1504](https://github.com/OpenReliant/openreliant/issues/1504)) ([9780a00](https://github.com/OpenReliant/openreliant/commit/9780a0022c1124b313afad54825880f4210cd86d)), closes [#1367](https://github.com/OpenReliant/openreliant/issues/1367)
* **coop:** play EJECT01 where the cockpit separates on clients ([#1505](https://github.com/OpenReliant/openreliant/issues/1505)) ([537bfc6](https://github.com/OpenReliant/openreliant/commit/537bfc6768e80dfc58c62a2f8c6afcb999e27181)), closes [#1368](https://github.com/OpenReliant/openreliant/issues/1368)
* destroy a torpedo in its tube when its carrier leaves its slot ([#1534](https://github.com/OpenReliant/openreliant/issues/1534)) ([89491a5](https://github.com/OpenReliant/openreliant/commit/89491a58511c881464a77adff3d467ab17ea3fec)), closes [#1532](https://github.com/OpenReliant/openreliant/issues/1532)
* end Scoop Up, the Ripper's grab and a limpet's dock when their target leaves its slot ([#1535](https://github.com/OpenReliant/openreliant/issues/1535)) ([00908a8](https://github.com/OpenReliant/openreliant/commit/00908a86d0c88d4628d61e0c4cfec39d01e69b0b)), closes [#1533](https://github.com/OpenReliant/openreliant/issues/1533)
* isolate failed arena joins and validate pilot target identity ([#1433](https://github.com/OpenReliant/openreliant/issues/1433)) ([1ad7537](https://github.com/OpenReliant/openreliant/commit/1ad7537e1b7574f4294e33fe8f01e58f967641af)), closes [#1431](https://github.com/OpenReliant/openreliant/issues/1431)
* keep a pilot's inputs half a step ahead of the host, not a whole one ([#1527](https://github.com/OpenReliant/openreliant/issues/1527)) ([c03b826](https://github.com/OpenReliant/openreliant/commit/c03b826fba0596708c8b6bd53011228f72735191)), closes [#1525](https://github.com/OpenReliant/openreliant/issues/1525)
* keep attachments and retreat orders tied to their original objects ([#1445](https://github.com/OpenReliant/openreliant/issues/1445)) ([fdd00d7](https://github.com/OpenReliant/openreliant/commit/fdd00d77456567cd3884b7cc85cf74e83aa61045)), closes [#946](https://github.com/OpenReliant/openreliant/issues/946)
* keep combat attribution tied to original objects ([#1358](https://github.com/OpenReliant/openreliant/issues/1358)) ([ffcb617](https://github.com/OpenReliant/openreliant/commit/ffcb617a2852cfe6eab629b4ac0f76145bac8ef2)), closes [#1352](https://github.com/OpenReliant/openreliant/issues/1352)
* keep delayed hits tied to the pilot who fired them ([#1436](https://github.com/OpenReliant/openreliant/issues/1436)) ([ab16e17](https://github.com/OpenReliant/openreliant/commit/ab16e17008e08881068cadc3bb0f836d259d094c)), closes [#1435](https://github.com/OpenReliant/openreliant/issues/1435)
* keep presentation subjects tied to their original objects ([#1359](https://github.com/OpenReliant/openreliant/issues/1359)) ([f0b47e6](https://github.com/OpenReliant/openreliant/commit/f0b47e6b52c5f22976a8a17954891f29bf8be7ec)), closes [#1353](https://github.com/OpenReliant/openreliant/issues/1353)
* keep projectile candidates and blast victims tied to original objects ([#1360](https://github.com/OpenReliant/openreliant/issues/1360)) ([6a0679f](https://github.com/OpenReliant/openreliant/commit/6a0679fc4e605df41dadef8df3470e8d8116a39f)), closes [#1357](https://github.com/OpenReliant/openreliant/issues/1357)
* keep screenshot runs off the desktop ([#1387](https://github.com/OpenReliant/openreliant/issues/1387)) ([a629369](https://github.com/OpenReliant/openreliant/commit/a629369947366366413fb99b04bdbd8b520f5ecb)), closes [#1385](https://github.com/OpenReliant/openreliant/issues/1385)
* keep targets tied to their original objects ([#1355](https://github.com/OpenReliant/openreliant/issues/1355)) ([ceacb78](https://github.com/OpenReliant/openreliant/commit/ceacb78e9becd37c0a4457c54857994a58c6dcb9)), closes [#1351](https://github.com/OpenReliant/openreliant/issues/1351)
* keep waiting connections out of pilots' slots and failures to one pilot ([#1523](https://github.com/OpenReliant/openreliant/issues/1523)) ([790d81a](https://github.com/OpenReliant/openreliant/commit/790d81afecd8af3e961794a241d847eebb66db70))
* **lan:** find LAN games on Windows, on the game's own port ([#1520](https://github.com/OpenReliant/openreliant/issues/1520)) ([ca431fc](https://github.com/OpenReliant/openreliant/commit/ca431fc2568bec56b117b0a32a47d4708ef1f0e9)), closes [#1519](https://github.com/OpenReliant/openreliant/issues/1519)
* match the original's arena spawn rules and Tag Bomb fuse ([#1521](https://github.com/OpenReliant/openreliant/issues/1521)) ([b9837ca](https://github.com/OpenReliant/openreliant/commit/b9837ca6dd3dabf96939fd97339c32643cd3b853))
* preserve arena state across joins, respawns and HUD updates ([#1477](https://github.com/OpenReliant/openreliant/issues/1477)) ([befd21c](https://github.com/OpenReliant/openreliant/commit/befd21c375f04445c992bd98b4dfb45b9f90463e)), closes [#1476](https://github.com/OpenReliant/openreliant/issues/1476)
* preserve camera selections and refresh component highlights ([#1364](https://github.com/OpenReliant/openreliant/issues/1364)) ([eae2ead](https://github.com/OpenReliant/openreliant/commit/eae2ead1fb7a195b7bdf31f3ddfcdd1f6384cb7e)), closes [#1361](https://github.com/OpenReliant/openreliant/issues/1361) [#1362](https://github.com/OpenReliant/openreliant/issues/1362) [#1363](https://github.com/OpenReliant/openreliant/issues/1363)
* restore retail multiplayer flight audio ([#1493](https://github.com/OpenReliant/openreliant/issues/1493)) ([e2c0ef7](https://github.com/OpenReliant/openreliant/commit/e2c0ef7ec901980e27d277ba5143c8e8e56b941a)), closes [#1491](https://github.com/OpenReliant/openreliant/issues/1491)
* withdraw a server's directory listing when it stops ([#1529](https://github.com/OpenReliant/openreliant/issues/1529)) ([a906d92](https://github.com/OpenReliant/openreliant/commit/a906d92be6d01452eb922019a7ebc3e83fbf0bdc)), closes [#1528](https://github.com/OpenReliant/openreliant/issues/1528)


### Performance

* buffer metrics scrapes and count slow simulation ticks ([#1497](https://github.com/OpenReliant/openreliant/issues/1497)) ([6a0a209](https://github.com/OpenReliant/openreliant/commit/6a0a209a2e72f27b36d0a553f3e0a53a830464bf))


### Documentation

* move the website to openreliant.space ([#1500](https://github.com/OpenReliant/openreliant/issues/1500)) ([e3326e8](https://github.com/OpenReliant/openreliant/commit/e3326e8f969be453051b7f0f57c19380fe737a13))
* player_controls' special cases are all accounted for ([#1538](https://github.com/OpenReliant/openreliant/issues/1538)) ([f93eb7f](https://github.com/OpenReliant/openreliant/commit/f93eb7fb622a0a9f7f034d9c7a9fc2262a7d1f0f)), closes [#722](https://github.com/OpenReliant/openreliant/issues/722)
* say what the host does where notes pointed at the closed multiplayer tracker ([#1542](https://github.com/OpenReliant/openreliant/issues/1542)) ([2118ec4](https://github.com/OpenReliant/openreliant/commit/2118ec4fe51fe89b25a7eb3e0fdfb12e23a7c894)), closes [#1537](https://github.com/OpenReliant/openreliant/issues/1537)


### Chores

* start the 1.1 release candidate cycle ([#1507](https://github.com/OpenReliant/openreliant/issues/1507)) ([27fbdce](https://github.com/OpenReliant/openreliant/commit/27fbdce1674af381d7c5efd0b22ad99ab1f2485a))

## [1.0.1](https://github.com/OpenReliant/openreliant/compare/v1.0.0...v1.0.1) (2026-11-16)


### Fixes

* let a ship go whose gate closes before it is through ([#1348](https://github.com/OpenReliant/openreliant/issues/1348)) ([d2c62de](https://github.com/OpenReliant/openreliant/commit/d2c62de0e27b6ee0c896c87d703cba94e79c4f0c))

## [1.0.0](https://github.com/OpenReliant/openreliant/compare/v1.0.0-rc.1...v1.0.0) (2026-11-10)


### Chores

* publish the 1.0.0 release ([#1344](https://github.com/OpenReliant/openreliant/issues/1344)) ([ece3666](https://github.com/OpenReliant/openreliant/commit/ece36668d25a3d2615057f439940f8e60453762f))

## [1.0.0-rc.1](https://github.com/OpenReliant/openreliant/compare/v0.21.0...v1.0.0-rc.1) (2026-11-03)


### Chores

* start the 1.0 release candidate cycle ([#1342](https://github.com/OpenReliant/openreliant/issues/1342)) ([9554c0d](https://github.com/OpenReliant/openreliant/commit/9554c0d491b03604d8df54ca5ce4ce84c1dcf583)), closes [#77](https://github.com/OpenReliant/openreliant/issues/77)

## [0.21.0](https://github.com/OpenReliant/openreliant/compare/v0.20.0...v0.21.0) (2026-10-29)


### Features

* a HUD display can change its layout after it registers ([#1331](https://github.com/OpenReliant/openreliant/issues/1331)) ([c8b34f2](https://github.com/OpenReliant/openreliant/commit/c8b34f25b7a01b04d590a37a941d2c67a56be6a0)), closes [#1028](https://github.com/OpenReliant/openreliant/issues/1028)
* a mission lists the ships its loadout offers, even ones its tier doesn't open yet ([#1337](https://github.com/OpenReliant/openreliant/issues/1337)) ([8e374b5](https://github.com/OpenReliant/openreliant/commit/8e374b5773c49a1ad63869602d74b305e9213ee1))
* a mod's ship type based on any ship flies with the cockpit it gives ([#1326](https://github.com/OpenReliant/openreliant/issues/1326)) ([827b446](https://github.com/OpenReliant/openreliant/commit/827b44654eca38ce37b0392c127a29ebc3fb67ed)), closes [#1004](https://github.com/OpenReliant/openreliant/issues/1004)
* CampaignMission.only_ship is deprecated in favour of loadout_ships ([8e374b5](https://github.com/OpenReliant/openreliant/commit/8e374b5773c49a1ad63869602d74b305e9213ee1))
* mods and missions choose which ships the player can land on ([#758](https://github.com/OpenReliant/openreliant/issues/758)) ([a5da736](https://github.com/OpenReliant/openreliant/commit/a5da736d0ae48e8e19aae84cc28441e771f39e0b))
* mods give movies in WebM or Matroska ([#1335](https://github.com/OpenReliant/openreliant/issues/1335)) ([aa9f972](https://github.com/OpenReliant/openreliant/commit/aa9f9721ef826da6bc6643a2aa8e13b9255263d3)), closes [#1179](https://github.com/OpenReliant/openreliant/issues/1179)
* scripts can hook PERMISSION TO LAND and choose the player's carrier ([a5da736](https://github.com/OpenReliant/openreliant/commit/a5da736d0ae48e8e19aae84cc28441e771f39e0b))
* the game's variables are records that mods add to and scripts read and set ([#1325](https://github.com/OpenReliant/openreliant/issues/1325)) ([4aabbec](https://github.com/OpenReliant/openreliant/commit/4aabbec2c359cb66ee77eda3c92edb1c9ff105bc)), closes [#1237](https://github.com/OpenReliant/openreliant/issues/1237) [#1322](https://github.com/OpenReliant/openreliant/issues/1322)
* the loadout's panels and the power ball draw a mod's larger picture at its size ([#1332](https://github.com/OpenReliant/openreliant/issues/1332)) ([84657d0](https://github.com/OpenReliant/openreliant/commit/84657d004160e72125eef01f3f38c70f4feb89c5)), closes [#509](https://github.com/OpenReliant/openreliant/issues/509)
* the log names a mod's sprite shape that is cut short ([#1329](https://github.com/OpenReliant/openreliant/issues/1329)) ([99ff9a2](https://github.com/OpenReliant/openreliant/commit/99ff9a2ae19d251e77a70cb324415f79462fedb6)), closes [#1079](https://github.com/OpenReliant/openreliant/issues/1079)
* the player's ship can land in the Badanov's and the Krasny's bay ([a5da736](https://github.com/OpenReliant/openreliant/commit/a5da736d0ae48e8e19aae84cc28441e771f39e0b))


### Fixes

* a loadout that offers one ship turns to the missile page and back ([8e374b5](https://github.com/OpenReliant/openreliant/commit/8e374b5773c49a1ad63869602d74b305e9213ee1))
* the pointer stays over what scripts draw on the menus ([#1330](https://github.com/OpenReliant/openreliant/issues/1330)) ([611e21d](https://github.com/OpenReliant/openreliant/commit/611e21de9d6b30fd38db84194260a9552202c40e)), closes [#1171](https://github.com/OpenReliant/openreliant/issues/1171)


### Documentation

* the roadmap shows 1.0 as the next step ([#1320](https://github.com/OpenReliant/openreliant/issues/1320)) ([fcab949](https://github.com/OpenReliant/openreliant/commit/fcab9494af0f032f80e2c91cdc120d84f5adc839))
* the website and its docs describe each page to search engines ([#1336](https://github.com/OpenReliant/openreliant/issues/1336)) ([b88666c](https://github.com/OpenReliant/openreliant/commit/b88666c46db8f64a1ebb1155b6c6ca6ea0c93200))
* the website lists a release's own milestone first ([#1323](https://github.com/OpenReliant/openreliant/issues/1323)) ([e2da113](https://github.com/OpenReliant/openreliant/commit/e2da1130b444d40c5cf8dd94116a6e8622676c29))

## [0.20.0](https://github.com/OpenReliant/openreliant/compare/v0.19.4...v0.20.0) (2026-10-22)


### Features

* the game runs on a thread of its own, at its own pace beside drawing ([b134516](https://github.com/OpenReliant/openreliant/commit/b13451687f8377923d04c08a2e1de6197f53e196))


### Fixes

* a surface function a player script gives an object lasts however it was set ([#1292](https://github.com/OpenReliant/openreliant/issues/1292)) ([00b06b2](https://github.com/OpenReliant/openreliant/commit/00b06b27e554801017e35a20f7be46a8db619135))
* mission source keeps a Proximity trigger's distance ([#1317](https://github.com/OpenReliant/openreliant/issues/1317)) ([ee3e747](https://github.com/OpenReliant/openreliant/commit/ee3e747728e81072ae57b71b55be915c0081b91e)), closes [#1313](https://github.com/OpenReliant/openreliant/issues/1313)
* the installer calls the English discs the English release ([#1318](https://github.com/OpenReliant/openreliant/issues/1318)) ([050b8a0](https://github.com/OpenReliant/openreliant/commit/050b8a0ef0c4802e22cb7495b5764f9a7b500252))
* the installer unpacks and knows the German release ([#1316](https://github.com/OpenReliant/openreliant/issues/1316)) ([11d8819](https://github.com/OpenReliant/openreliant/commit/11d8819661154363047c0e82e84a1cf6dc9d4a68)), closes [#1304](https://github.com/OpenReliant/openreliant/issues/1304) [#1306](https://github.com/OpenReliant/openreliant/issues/1306)
* the missile view follows its missile where it is drawn ([#1297](https://github.com/OpenReliant/openreliant/issues/1297)) ([859aa36](https://github.com/OpenReliant/openreliant/commit/859aa3617a22cdc0bc6db9b18ac5bafc3b45dbf9))


### Documentation

* the website shows the mission editor and what it does today ([#1283](https://github.com/OpenReliant/openreliant/issues/1283)) ([830f0ae](https://github.com/OpenReliant/openreliant/commit/830f0ae4495ea514cbd156500c54697babf8fd0c))


### Chores

* release 0.20.0 ([#1319](https://github.com/OpenReliant/openreliant/issues/1319)) ([f6f84e5](https://github.com/OpenReliant/openreliant/commit/f6f84e59dd132c1188e18e99646b5ff4c59283a6))

## [0.19.4](https://github.com/OpenReliant/openreliant/compare/v0.19.3...v0.19.4) (2026-10-19)


### Fixes

* effects on ships' parts show again, and wrecks that missions place burn ([#1273](https://github.com/OpenReliant/openreliant/issues/1273)) ([6970de0](https://github.com/OpenReliant/openreliant/commit/6970de0bac52b06715e1e73323aa87008eac0e3a)), closes [#1270](https://github.com/OpenReliant/openreliant/issues/1270) [#1271](https://github.com/OpenReliant/openreliant/issues/1271) [#1272](https://github.com/OpenReliant/openreliant/issues/1272)
* force fields flicker at the game's pace at any frame rate ([#1275](https://github.com/OpenReliant/openreliant/issues/1275)) ([52a8812](https://github.com/OpenReliant/openreliant/commit/52a8812d4ad8a5aa1493f93d4798593a2ccd0812)), closes [#1274](https://github.com/OpenReliant/openreliant/issues/1274)
* the first key press and the first sight of the sun no longer hold up a frame ([#1269](https://github.com/OpenReliant/openreliant/issues/1269)) ([91b7fe0](https://github.com/OpenReliant/openreliant/commit/91b7fe0f0c2c3e252468b2651d95a85516621489)), closes [#1267](https://github.com/OpenReliant/openreliant/issues/1267)
* tractor beams, ion cannons and gates stay steady at any frame rate ([#1266](https://github.com/OpenReliant/openreliant/issues/1266)) ([7aebe6d](https://github.com/OpenReliant/openreliant/commit/7aebe6df398089db7a17f420ba86648cbadb708c)), closes [#1265](https://github.com/OpenReliant/openreliant/issues/1265)

## [0.19.3](https://github.com/OpenReliant/openreliant/compare/v0.19.2...v0.19.3) (2026-10-17)


### Fixes

* a mission's textures and shaders get ready while it loads ([#1260](https://github.com/OpenReliant/openreliant/issues/1260)) ([99f501c](https://github.com/OpenReliant/openreliant/commit/99f501cd2a3e135823913487a3cad16427f79960)), closes [#1259](https://github.com/OpenReliant/openreliant/issues/1259)
* the locker's medals come and go with the lid ([#1257](https://github.com/OpenReliant/openreliant/issues/1257)) ([8ebbad3](https://github.com/OpenReliant/openreliant/commit/8ebbad3c8a7287a092d102922e740e3f93937e0f)), closes [#1193](https://github.com/OpenReliant/openreliant/issues/1193)

## [0.19.2](https://github.com/OpenReliant/openreliant/compare/v0.19.1...v0.19.2) (2026-10-17)


### Fixes

* cloaks and blind fire no longer depend on what is drawn ([#1254](https://github.com/OpenReliant/openreliant/issues/1254)) ([421c7a4](https://github.com/OpenReliant/openreliant/commit/421c7a4660ffeb3d10c68f457f24eee1d49699b4))
* warp tunnels open without steps and bright shards ([#1256](https://github.com/OpenReliant/openreliant/issues/1256)) ([dc65139](https://github.com/OpenReliant/openreliant/commit/dc651399602aeb9e531f4d70821e129a6240f93a)), closes [#1225](https://github.com/OpenReliant/openreliant/issues/1225)


### Documentation

* the website's next step shows the current release's progress ([#1252](https://github.com/OpenReliant/openreliant/issues/1252)) ([8412bb9](https://github.com/OpenReliant/openreliant/commit/8412bb94ed0f1c069797c67e1c2ddfa5294bb066))

## [0.19.1](https://github.com/OpenReliant/openreliant/compare/v0.19.0...v0.19.1) (2026-10-17)


### Fixes

* the lens flares no longer vanish in missions without a sun marker ([#1247](https://github.com/OpenReliant/openreliant/issues/1247)) ([98fe7cd](https://github.com/OpenReliant/openreliant/commit/98fe7cd7e8385263f78c52b69bf68e3215cf06be))

## [0.19.0](https://github.com/OpenReliant/openreliant/compare/v0.18.0...v0.19.0) (2026-10-16)


### Features

* the game's frame work runs once a tick, apart from drawing ([#1227](https://github.com/OpenReliant/openreliant/issues/1227)) ([8a5db86](https://github.com/OpenReliant/openreliant/commit/8a5db8683a54387045813d56b57c0fd1b1371680))
* the radio times its lines by the game's ticks, heard or not ([#1238](https://github.com/OpenReliant/openreliant/issues/1238)) ([657a02d](https://github.com/OpenReliant/openreliant/commit/657a02d71e42a174b65d75ab9d2fcc7e93aeb284))


### Fixes

* a nanny ship takes in a pod the destroyed Antanov had claimed ([#1236](https://github.com/OpenReliant/openreliant/issues/1236)) ([00bab71](https://github.com/OpenReliant/openreliant/commit/00bab71d3f8a089e9885abbe1d0f7c38a697c911)), closes [#1196](https://github.com/OpenReliant/openreliant/issues/1196)
* a restart starts with the devices fully charged ([#1235](https://github.com/OpenReliant/openreliant/issues/1235)) ([1b5b770](https://github.com/OpenReliant/openreliant/commit/1b5b770d6b987a94fb9414ea1243beff8b9a4538)), closes [#1226](https://github.com/OpenReliant/openreliant/issues/1226)
* components are numbered in the original's order ([#1234](https://github.com/OpenReliant/openreliant/issues/1234)) ([28f5477](https://github.com/OpenReliant/openreliant/commit/28f5477c0800c8dfe6fffdc8e1d2cd0a2ce9d423)), closes [#1224](https://github.com/OpenReliant/openreliant/issues/1224) [#1231](https://github.com/OpenReliant/openreliant/issues/1231)
* drawing leaves the planets, the bounds and the type counts as the game had them ([#1230](https://github.com/OpenReliant/openreliant/issues/1230)) ([e39dd6e](https://github.com/OpenReliant/openreliant/commit/e39dd6e32cd2e17344c5aeed7e9fa7a1b0bbd00a))
* the effects the game sets off draw random numbers of their own ([#1233](https://github.com/OpenReliant/openreliant/issues/1233)) ([fedadec](https://github.com/OpenReliant/openreliant/commit/fedadec50364be60e6d22c76f92a965349a87896))

## [0.18.0](https://github.com/OpenReliant/openreliant/compare/v0.17.0...v0.18.0) (2026-10-15)


### Features

* a mod's missions and models can use the records of the mods it requires ([#1221](https://github.com/OpenReliant/openreliant/issues/1221)) ([fdb46bd](https://github.com/OpenReliant/openreliant/commit/fdb46bddd1d9e7b9d4a787cb941cd7e11d0cbf25)), closes [#1219](https://github.com/OpenReliant/openreliant/issues/1219)
* a mod's scripts name the records it adds by their own names ([#1223](https://github.com/OpenReliant/openreliant/issues/1223)) ([3bbaed9](https://github.com/OpenReliant/openreliant/commit/3bbaed9a1b6c74cc9cc0177bd8b1558e27907d81)), closes [#1220](https://github.com/OpenReliant/openreliant/issues/1220)

## [0.17.0](https://github.com/OpenReliant/openreliant/compare/v0.16.0...v0.17.0) (2026-10-15)


### Features

* a game mode's briefing room can play the walk into the room ([#1216](https://github.com/OpenReliant/openreliant/issues/1216)) ([c181e72](https://github.com/OpenReliant/openreliant/commit/c181e7265e37ae24581c2f04c40c111871689dda))
* the player's launch records the carrier from any style ([#1191](https://github.com/OpenReliant/openreliant/issues/1191)) ([18d36e7](https://github.com/OpenReliant/openreliant/commit/18d36e7a21b03400ef7982afe397fb10c7bb2537)), closes [#1187](https://github.com/OpenReliant/openreliant/issues/1187)
* the player's ship lands in a hangar bay of any carrier that launches from one ([#1192](https://github.com/OpenReliant/openreliant/issues/1192)) ([cbb3af1](https://github.com/OpenReliant/openreliant/commit/cbb3af113e78aaa18c96ec4ac77c5d7995d1645c)), closes [#1188](https://github.com/OpenReliant/openreliant/issues/1188)


### Fixes

* a mission launches ships from a mod's carrier type ([#1189](https://github.com/OpenReliant/openreliant/issues/1189)) ([f29cef7](https://github.com/OpenReliant/openreliant/commit/f29cef7daf7a6b83c641292d29758637664697dc)), closes [#1185](https://github.com/OpenReliant/openreliant/issues/1185)

## [0.16.0](https://github.com/OpenReliant/openreliant/compare/v0.15.0...v0.16.0) (2026-10-15)


### Features

* the editor link's live scene, timeline and console, and --mods ([#1214](https://github.com/OpenReliant/openreliant/issues/1214)) ([05a8555](https://github.com/OpenReliant/openreliant/commit/05a855514233a307183d59f59baead665ac8a63b)), closes [#1059](https://github.com/OpenReliant/openreliant/issues/1059) [#1207](https://github.com/OpenReliant/openreliant/issues/1207) [#1201](https://github.com/OpenReliant/openreliant/issues/1201) [#1202](https://github.com/OpenReliant/openreliant/issues/1202)


### Fixes

* the names a mod gives its ship types and pilots reach the game ([#1190](https://github.com/OpenReliant/openreliant/issues/1190)) ([66a0fc1](https://github.com/OpenReliant/openreliant/commit/66a0fc140c5f9d9af22a2e47f2cee7eb0c14b948)), closes [#1186](https://github.com/OpenReliant/openreliant/issues/1186)


### Documentation

* the editor link's messages, the original's and OpenReliant's own ([#1212](https://github.com/OpenReliant/openreliant/issues/1212)) ([4a2bc7c](https://github.com/OpenReliant/openreliant/commit/4a2bc7c2375ff98a567c3783928683e899290a52))

## [0.15.0](https://github.com/OpenReliant/openreliant/compare/v0.14.0...v0.15.0) (2026-10-14)


### Features

* what the editor's debugger needs from the link and the compiler ([#1208](https://github.com/OpenReliant/openreliant/issues/1208)) ([0f92996](https://github.com/OpenReliant/openreliant/commit/0f929963ecde98b3e1b8a1efa9365089b4e01dbb)), closes [#1206](https://github.com/OpenReliant/openreliant/issues/1206)

## [0.14.0](https://github.com/OpenReliant/openreliant/compare/v0.13.0...v0.14.0) (2026-10-14)


### Features

* mods add tracks to the CD player after the game's 24 ([#1182](https://github.com/OpenReliant/openreliant/issues/1182)) ([8245b35](https://github.com/OpenReliant/openreliant/commit/8245b3544e2128e4e19c1e7df5a8fd9eaaff1224)), closes [#1177](https://github.com/OpenReliant/openreliant/issues/1177)
* mods can change the CD player's tracks ([#1168](https://github.com/OpenReliant/openreliant/issues/1168)) ([0130c68](https://github.com/OpenReliant/openreliant/commit/0130c6880431d7eced07d963026ce239c5ffbc4b)), closes [#1167](https://github.com/OpenReliant/openreliant/issues/1167)
* mods follow the rooms, change their views and page the CD player ([#1172](https://github.com/OpenReliant/openreliant/issues/1172)) ([114b3c0](https://github.com/OpenReliant/openreliant/commit/114b3c06553da3d989eaa24db15b733a7661be2e)), closes [#1169](https://github.com/OpenReliant/openreliant/issues/1169) [#1170](https://github.com/OpenReliant/openreliant/issues/1170)
* mods replace single sounds of the game's sound banks ([#1181](https://github.com/OpenReliant/openreliant/issues/1181)) ([1bf67a5](https://github.com/OpenReliant/openreliant/commit/1bf67a5c5c43cec61a70358f95194b72fab5fee6)), closes [#1175](https://github.com/OpenReliant/openreliant/issues/1175)
* mods' music and lines in FLAC, and music in MP3 ([#1174](https://github.com/OpenReliant/openreliant/issues/1174)) ([e7efae3](https://github.com/OpenReliant/openreliant/commit/e7efae3c2ce532206837a085320880ac7123ecdc)), closes [#1173](https://github.com/OpenReliant/openreliant/issues/1173)
* mods' music, lines and sounds in Ogg Vorbis and Opus ([#1184](https://github.com/OpenReliant/openreliant/issues/1184)) ([9d02d06](https://github.com/OpenReliant/openreliant/commit/9d02d068e958715601cc4d4cc36e1075774075f6)), closes [#1176](https://github.com/OpenReliant/openreliant/issues/1176)
* script sounds fade out at their far distance ([#1199](https://github.com/OpenReliant/openreliant/issues/1199)) ([3dcac56](https://github.com/OpenReliant/openreliant/commit/3dcac560456bb2ff58498390c6b15f672c93b5f3))
* scripts play mods' own sounds and control the music ([#1194](https://github.com/OpenReliant/openreliant/issues/1194)) ([2cdacdf](https://github.com/OpenReliant/openreliant/commit/2cdacdfa8b18b7ee1628f2dbd1f738d2ded17058)), closes [#1178](https://github.com/OpenReliant/openreliant/issues/1178)


### Fixes

* OpenAL frees unused sound buffers past a memory budget ([#1198](https://github.com/OpenReliant/openreliant/issues/1198)) ([48f9505](https://github.com/OpenReliant/openreliant/commit/48f95059c29b3ba42ded5f9647a52a463380e4b8)), closes [#1195](https://github.com/OpenReliant/openreliant/issues/1195)
* the CD player keeps its track while the window is away ([#1183](https://github.com/OpenReliant/openreliant/issues/1183)) ([46e89cd](https://github.com/OpenReliant/openreliant/commit/46e89cd570a08b539a09c74a08a588ffe7d36e35))


### Documentation

* a shorter menu on the website ([#1166](https://github.com/OpenReliant/openreliant/issues/1166)) ([cc6d705](https://github.com/OpenReliant/openreliant/commit/cc6d70512166cd67c3231d688f3e794d5b553fba))
* the website and its docs show OpenReliant's icon as their favicon ([#1164](https://github.com/OpenReliant/openreliant/issues/1164)) ([28f9b1a](https://github.com/OpenReliant/openreliant/commit/28f9b1af719561e32787f8511bf749856c666952))

## [0.13.0](https://github.com/OpenReliant/openreliant/compare/v0.12.0...v0.13.0) (2026-10-13)


### Features

* CANCEL stops a download on the GET MODS screen ([#1133](https://github.com/OpenReliant/openreliant/issues/1133)) ([0f7ef45](https://github.com/OpenReliant/openreliant/commit/0f7ef45362909ca40d198ae255a8a00c9e7dbe87)), closes [#1040](https://github.com/OpenReliant/openreliant/issues/1040)
* definitions of mission source for luau-lsp ([#1143](https://github.com/OpenReliant/openreliant/issues/1143)) ([3232a4b](https://github.com/OpenReliant/openreliant/commit/3232a4b7ea6131d58ae12f7bed012db8a2cfd3d9)), closes [#1142](https://github.com/OpenReliant/openreliant/issues/1142)
* Luau's own parser reads mission source ([#1134](https://github.com/OpenReliant/openreliant/issues/1134)) ([466f5cd](https://github.com/OpenReliant/openreliant/commit/466f5cd913288359d3d126fd12c8886529491b13)), closes [#1132](https://github.com/OpenReliant/openreliant/issues/1132)
* mission scripts read as statements and lower back to the same bytes ([#1128](https://github.com/OpenReliant/openreliant/issues/1128)) ([3e0b0e8](https://github.com/OpenReliant/openreliant/commit/3e0b0e8a0095b6609fedfa6466f583c3da98428f)), closes [#1127](https://github.com/OpenReliant/openreliant/issues/1127)
* OpenReliant has an icon ([#1161](https://github.com/OpenReliant/openreliant/issues/1161)) ([cb84620](https://github.com/OpenReliant/openreliant/commit/cb846205b93c00e05a734f431ad6f7767a90d33e)), closes [#670](https://github.com/OpenReliant/openreliant/issues/670)
* releases list checksums and attest their builds ([#1158](https://github.com/OpenReliant/openreliant/issues/1158)) ([a861aaa](https://github.com/OpenReliant/openreliant/commit/a861aaab9df4bf846112b899b54c87eca8fe2b24)), closes [#1157](https://github.com/OpenReliant/openreliant/issues/1157)
* scripts can have a missile home, as the AI's Screamers do ([#1154](https://github.com/OpenReliant/openreliant/issues/1154)) ([f8eec1e](https://github.com/OpenReliant/openreliant/commit/f8eec1e15b13c6db56885f110d48a5c03e3ac065)), closes [#1119](https://github.com/OpenReliant/openreliant/issues/1119)
* sltool dte build compiles mission source into a mission file ([#1137](https://github.com/OpenReliant/openreliant/issues/1137)) ([6830dd2](https://github.com/OpenReliant/openreliant/commit/6830dd2b3d41fc4be13a5807b13fa1cee8687427)), closes [#1136](https://github.com/OpenReliant/openreliant/issues/1136)
* sltool dte decompile writes a mission as Luau source ([#1131](https://github.com/OpenReliant/openreliant/issues/1131)) ([38e85b5](https://github.com/OpenReliant/openreliant/commit/38e85b544fc685344e53f68ebc67bef1f0f59fb4)), closes [#1130](https://github.com/OpenReliant/openreliant/issues/1130)
* the mods screen says which installed mods have an update ([#1135](https://github.com/OpenReliant/openreliant/issues/1135)) ([a5542d6](https://github.com/OpenReliant/openreliant/commit/a5542d6bb7bab6fcf6bf563139a4d4d986aac794)), closes [#1041](https://github.com/OpenReliant/openreliant/issues/1041)
* the music example replaces the main menu's piece and keeps its loop point ([#1129](https://github.com/OpenReliant/openreliant/issues/1129)) ([98a5f9a](https://github.com/OpenReliant/openreliant/commit/98a5f9ad2e4863997a17ea73ea7965b9a8912fdc))
* the reference of mission source, generated from the game's tables ([#1147](https://github.com/OpenReliant/openreliant/issues/1147)) ([e061179](https://github.com/OpenReliant/openreliant/commit/e06117926d23002f084177870ee8560748da1696)), closes [#1146](https://github.com/OpenReliant/openreliant/issues/1146)
* the Windows executables carry version information and a manifest ([#1156](https://github.com/OpenReliant/openreliant/issues/1156)) ([022abc2](https://github.com/OpenReliant/openreliant/commit/022abc2678088e72d1ae59092ee579e0eadce4b9)), closes [#1138](https://github.com/OpenReliant/openreliant/issues/1138)


### Fixes

* GET MODS gives up on stalled servers, never holds up quitting, and keeps remote links off the player's machine ([#1124](https://github.com/OpenReliant/openreliant/issues/1124)) ([0d05d1e](https://github.com/OpenReliant/openreliant/commit/0d05d1e84e668e69471caa763edef05a5de0556d)), closes [#1114](https://github.com/OpenReliant/openreliant/issues/1114) [#1069](https://github.com/OpenReliant/openreliant/issues/1069) [#1070](https://github.com/OpenReliant/openreliant/issues/1070)
* the scripting API's definitions load in current luau-lsp ([#1141](https://github.com/OpenReliant/openreliant/issues/1141)) ([87fa067](https://github.com/OpenReliant/openreliant/commit/87fa0675990d0caf2d9dd87217e778384e02dbfc)), closes [#1140](https://github.com/OpenReliant/openreliant/issues/1140)
* the scripting definitions load in luau-lsp's new type solver ([#1152](https://github.com/OpenReliant/openreliant/issues/1152)) ([b049449](https://github.com/OpenReliant/openreliant/commit/b0494497c9fdd25d41f3f9f2605bf36f52a1df0d)), closes [#1139](https://github.com/OpenReliant/openreliant/issues/1139)


### Documentation

* a guide to writing missions, for beginners ([#1149](https://github.com/OpenReliant/openreliant/issues/1149)) ([04289ef](https://github.com/OpenReliant/openreliant/commit/04289eff30f24e9a5fd3e910da1a0fd4848df72f)), closes [#1148](https://github.com/OpenReliant/openreliant/issues/1148)
* the mission guide shows how to change one of the game's missions ([#1151](https://github.com/OpenReliant/openreliant/issues/1151)) ([fb7d9e7](https://github.com/OpenReliant/openreliant/commit/fb7d9e72f861056be49e73490dded019c84afb2e)), closes [#1150](https://github.com/OpenReliant/openreliant/issues/1150)
* why a trigger's code and fields aren't typed by its condition ([#1153](https://github.com/OpenReliant/openreliant/issues/1153)) ([3a08501](https://github.com/OpenReliant/openreliant/commit/3a0850157d14eaa0a7000a154a6e8a15edc05cd5)), closes [#1144](https://github.com/OpenReliant/openreliant/issues/1144)

## [0.12.0](https://github.com/OpenReliant/openreliant/compare/v0.11.1...v0.12.0) (2026-10-12)


### Features

* a mod can give the planets a light colour of its own ([#1121](https://github.com/OpenReliant/openreliant/issues/1121)) ([f37e21b](https://github.com/OpenReliant/openreliant/commit/f37e21b9a10adef8af407b034de5039b3715f495))
* a mod's shader can include other GLSL files of its mod ([#1116](https://github.com/OpenReliant/openreliant/issues/1116)) ([6150376](https://github.com/OpenReliant/openreliant/commit/615037675e2abea0f05b071af9b5445320b63670)), closes [#1115](https://github.com/OpenReliant/openreliant/issues/1115)
* a mod's surface function can add sunlight that haze scatters toward the eye ([#1113](https://github.com/OpenReliant/openreliant/issues/1113)) ([7322f73](https://github.com/OpenReliant/openreliant/commit/7322f7312fd986512d172761309d99f48fb6f0bb)), closes [#1112](https://github.com/OpenReliant/openreliant/issues/1112)
* a mod's surface function can draw a planet's atmosphere ([#1108](https://github.com/OpenReliant/openreliant/issues/1108)) ([5e2d070](https://github.com/OpenReliant/openreliant/commit/5e2d070f552bc179ab5c01b39412c7070c627f98)), closes [#1107](https://github.com/OpenReliant/openreliant/issues/1107)
* a mod's surface function can hold its light back from the bloom ([#1111](https://github.com/OpenReliant/openreliant/issues/1111)) ([9bba3cb](https://github.com/OpenReliant/openreliant/commit/9bba3cb2864eb37044890eb5372d19f118d481b1)), closes [#1110](https://github.com/OpenReliant/openreliant/issues/1110)
* the mods screen installs mods from the catalogue on the web ([#1042](https://github.com/OpenReliant/openreliant/issues/1042)) ([2035a1f](https://github.com/OpenReliant/openreliant/commit/2035a1f4b78ccd9081cbb6508b2d8ce08659f08b))


### Fixes

* a mod's atmosphere adds its light to the sky in linear light ([#1118](https://github.com/OpenReliant/openreliant/issues/1118)) ([76310a7](https://github.com/OpenReliant/openreliant/commit/76310a7d0d83b6a0921c0633c80e5050eaff9130)), closes [#1117](https://github.com/OpenReliant/openreliant/issues/1117)
* the planets take the light colour a mod gives them ([#1122](https://github.com/OpenReliant/openreliant/issues/1122)) ([1711f0b](https://github.com/OpenReliant/openreliant/commit/1711f0bdcf7764a36a583b2cee8b47d19720e662))


### Documentation

* a mod's atmosphere ring is lit by the planets' own light, and rings set its unit ([#1123](https://github.com/OpenReliant/openreliant/issues/1123)) ([a05c89d](https://github.com/OpenReliant/openreliant/commit/a05c89d2270771da76f33b503de8e827da18e5a1))

## [0.11.1](https://github.com/OpenReliant/openreliant/compare/v0.11.0...v0.11.1) (2026-10-12)


### CI

* note that immutable releases must stay off for the builds to attach ([#1105](https://github.com/OpenReliant/openreliant/issues/1105)) ([2dcfec5](https://github.com/OpenReliant/openreliant/commit/2dcfec593c418037a5747a291994c4f423cd6a57))

## [0.11.0](https://github.com/OpenReliant/openreliant/compare/v0.10.1...v0.11.0) (2026-10-12)


### Features

* script listings name the order SetAI gives ([#1097](https://github.com/OpenReliant/openreliant/issues/1097)) ([7f916a1](https://github.com/OpenReliant/openreliant/commit/7f916a126d913f5bd90cc5c62806b1a0e8fd2f7c)), closes [#883](https://github.com/OpenReliant/openreliant/issues/883)
* scripts read and change the planets, and add new ones such as Earth ([#1094](https://github.com/OpenReliant/openreliant/issues/1094)) ([a5d221e](https://github.com/OpenReliant/openreliant/commit/a5d221e1a0301f78639a2f99f43ee7cb86d2a481)), closes [#1092](https://github.com/OpenReliant/openreliant/issues/1092) [#1083](https://github.com/OpenReliant/openreliant/issues/1083)
* sltool reads Privateer 2's sound banks, and the docs compare it with StarLancer ([#1075](https://github.com/OpenReliant/openreliant/issues/1075)) ([a62899c](https://github.com/OpenReliant/openreliant/commit/a62899c8dc1370d1eb235f5f544ad481d85d8674))
* surface functions read the sun and their object's frame ([#1093](https://github.com/OpenReliant/openreliant/issues/1093)) ([89798bb](https://github.com/OpenReliant/openreliant/commit/89798bb71cb4629ae9cad250bcbde43033a95361)), closes [#1084](https://github.com/OpenReliant/openreliant/issues/1084)
* the player hears their own ship jump in after a long jump ([#1101](https://github.com/OpenReliant/openreliant/issues/1101)) ([9cd2096](https://github.com/OpenReliant/openreliant/commit/9cd209609ea0def5ffd20cf2de0a47d8d857ce35)), closes [#974](https://github.com/OpenReliant/openreliant/issues/974)
* the sun's glare hides the stars near it ([#1095](https://github.com/OpenReliant/openreliant/issues/1095)) ([761bf6d](https://github.com/OpenReliant/openreliant/commit/761bf6d5d416f9e3622fe21f689f6c69089ec9bf)), closes [#390](https://github.com/OpenReliant/openreliant/issues/390)
* Titan's bombardment in mission 25 shows ([#1096](https://github.com/OpenReliant/openreliant/issues/1096)) ([a348641](https://github.com/OpenReliant/openreliant/commit/a34864160ae7f64ec8545a6bafe41458a5ccb954)), closes [#900](https://github.com/OpenReliant/openreliant/issues/900)


### Fixes

* --skip-launch no longer hangs where the script waits for a radio line ([#1100](https://github.com/OpenReliant/openreliant/issues/1100)) ([a31c289](https://github.com/OpenReliant/openreliant/commit/a31c2892b8586d9047b1ce162777d62c2ca288ac)), closes [#1099](https://github.com/OpenReliant/openreliant/issues/1099)
* a Jack Hammer breaks the Latov's shaft and the Czar's core cover ([#1103](https://github.com/OpenReliant/openreliant/issues/1103)) ([cef3e3f](https://github.com/OpenReliant/openreliant/commit/cef3e3fce5b987d778f3eb49f070accd99d19315)), closes [#1091](https://github.com/OpenReliant/openreliant/issues/1091)
* a mod's shader that the GPU refuses is left out, rather than blanking the game ([#1080](https://github.com/OpenReliant/openreliant/issues/1080)) ([e9bfbd8](https://github.com/OpenReliant/openreliant/commit/e9bfbd8aa1ec805ba73b41824af14d217859eacb)), closes [#938](https://github.com/OpenReliant/openreliant/issues/938) [#965](https://github.com/OpenReliant/openreliant/issues/965)
* mission 251's satellites no longer turn everything yellow ([#1086](https://github.com/OpenReliant/openreliant/issues/1086)) ([49ddf0e](https://github.com/OpenReliant/openreliant/commit/49ddf0e82679fc6d32e7e5794165b040cebbcfa4)), closes [#1085](https://github.com/OpenReliant/openreliant/issues/1085)
* mods' scripts keep to their limits, and can't crash or stall the game ([#1078](https://github.com/OpenReliant/openreliant/issues/1078)) ([205bd32](https://github.com/OpenReliant/openreliant/commit/205bd3252786a4712e514425fde74304142ab752)), closes [#926](https://github.com/OpenReliant/openreliant/issues/926) [#927](https://github.com/OpenReliant/openreliant/issues/927) [#928](https://github.com/OpenReliant/openreliant/issues/928) [#929](https://github.com/OpenReliant/openreliant/issues/929) [#930](https://github.com/OpenReliant/openreliant/issues/930) [#931](https://github.com/OpenReliant/openreliant/issues/931)
* orders, squads and scripts from missions and mods can't hang or crash the game ([#1073](https://github.com/OpenReliant/openreliant/issues/1073)) ([5262627](https://github.com/OpenReliant/openreliant/commit/526262755b0a1f8ed4a1e509ce27ab05ee8e24f5)), closes [#924](https://github.com/OpenReliant/openreliant/issues/924) [#935](https://github.com/OpenReliant/openreliant/issues/935) [#936](https://github.com/OpenReliant/openreliant/issues/936) [#937](https://github.com/OpenReliant/openreliant/issues/937) [#941](https://github.com/OpenReliant/openreliant/issues/941)
* the file readers refuse what a hostile file asks for ([#1071](https://github.com/OpenReliant/openreliant/issues/1071)) ([fa4ecff](https://github.com/OpenReliant/openreliant/commit/fa4ecffe27cdaf6d847cdb407151aec986ba69d6)), closes [#923](https://github.com/OpenReliant/openreliant/issues/923) [#932](https://github.com/OpenReliant/openreliant/issues/932) [#933](https://github.com/OpenReliant/openreliant/issues/933) [#934](https://github.com/OpenReliant/openreliant/issues/934)
* the mods' state kept with a saved game always reads back ([#1081](https://github.com/OpenReliant/openreliant/issues/1081)) ([dd94d62](https://github.com/OpenReliant/openreliant/commit/dd94d624f7e1ce27f4ebc4c2e61f5c9d84cc97e9)), closes [#1076](https://github.com/OpenReliant/openreliant/issues/1076)


### Documentation

* name the mission records' last unknown fields ([#1098](https://github.com/OpenReliant/openreliant/issues/1098)) ([1edebfa](https://github.com/OpenReliant/openreliant/commit/1edebfa95a186688b1c71ca621939a22dde78045)), closes [#12](https://github.com/OpenReliant/openreliant/issues/12)

## [0.10.1](https://github.com/OpenReliant/openreliant/compare/v0.10.0...v0.10.1) (2026-10-11)


### Fixes

* the installer knows the French release, and the French Krasny loads ([#1067](https://github.com/OpenReliant/openreliant/issues/1067)) ([0aa1f86](https://github.com/OpenReliant/openreliant/commit/0aa1f8604ae1e70aba4463df3051791a7f1266a6)), closes [#1065](https://github.com/OpenReliant/openreliant/issues/1065) [#1066](https://github.com/OpenReliant/openreliant/issues/1066)

## [0.10.0](https://github.com/OpenReliant/openreliant/compare/v0.9.0...v0.10.0) (2026-10-10)


### Features

* OpenReliant tells the player when a newer release is out ([#1063](https://github.com/OpenReliant/openreliant/issues/1063)) ([d7ad8ab](https://github.com/OpenReliant/openreliant/commit/d7ad8ab708a25b65614599a86fa2e04b5ef599fa)), closes [#1062](https://github.com/OpenReliant/openreliant/issues/1062)
* sltool converts Battlestar Galactica's models to glTF ([#1038](https://github.com/OpenReliant/openreliant/issues/1038)) ([8e580d9](https://github.com/OpenReliant/openreliant/commit/8e580d977251b6854227139f7356779ff1b3791e))
* sltool reads Battlestar Galactica's archives ([#1035](https://github.com/OpenReliant/openreliant/issues/1035)) ([078600b](https://github.com/OpenReliant/openreliant/commit/078600bec9b372601a21cc84f32124f6316e73d2))
* the editor link, and openreliant debug to step through mission scripts ([#1058](https://github.com/OpenReliant/openreliant/issues/1058)) ([0f01ec9](https://github.com/OpenReliant/openreliant/commit/0f01ec91f536e14e217ece884911bc9fac868a35))


### Fixes

* a mod's license.txt and Markdown files don't count as game files ([#1047](https://github.com/OpenReliant/openreliant/issues/1047)) ([cf5b79f](https://github.com/OpenReliant/openreliant/commit/cf5b79ffe0b119f52e5c186cd6cfd86ba3c0d149)), closes [#1043](https://github.com/OpenReliant/openreliant/issues/1043)
* a warping ship moves along its own orientation, and OpenAL gets only finite values ([#1050](https://github.com/OpenReliant/openreliant/issues/1050)) ([7d744a5](https://github.com/OpenReliant/openreliant/commit/7d744a569114335dc4adeaad99730826668b22c9)), closes [#971](https://github.com/OpenReliant/openreliant/issues/971)
* settings changed in the rooms are saved when the window closes there ([#1048](https://github.com/OpenReliant/openreliant/issues/1048)) ([7c43002](https://github.com/OpenReliant/openreliant/commit/7c43002ccc9fd1916f0f95cd8a6edb227ec169e3)), closes [#940](https://github.com/OpenReliant/openreliant/issues/940)
* the engine's sound and the radio's line stop when a mission ends ([#1046](https://github.com/OpenReliant/openreliant/issues/1046)) ([af98169](https://github.com/OpenReliant/openreliant/commit/af98169c04317e11709bf8608aed33d639d14c5b)), closes [#973](https://github.com/OpenReliant/openreliant/issues/973) [#1045](https://github.com/OpenReliant/openreliant/issues/1045)
* the pause menu's joystick and monitor icons are solid, as the original draws them ([#1054](https://github.com/OpenReliant/openreliant/issues/1054)) ([fe08882](https://github.com/OpenReliant/openreliant/commit/fe0888249c5048f2d21d43baa5b80385996e5d6d)), closes [#1055](https://github.com/OpenReliant/openreliant/issues/1055)
* the player's files are written safely, and a save after its companions ([#1049](https://github.com/OpenReliant/openreliant/issues/1049)) ([d9b5351](https://github.com/OpenReliant/openreliant/commit/d9b535115651a8e97278a044a479892f7bdf0c2c)), closes [#939](https://github.com/OpenReliant/openreliant/issues/939)


### Documentation

* CONTRIBUTING.md says which text uses which spelling ([#1044](https://github.com/OpenReliant/openreliant/issues/1044)) ([cb1c153](https://github.com/OpenReliant/openreliant/commit/cb1c1533974e301dbce4ccda40c4b4e6e5505900))
* one website section for where OpenReliant stands and what's coming ([#1064](https://github.com/OpenReliant/openreliant/issues/1064)) ([c384d1a](https://github.com/OpenReliant/openreliant/commit/c384d1aca10dbb868bf0a2a37f3eabc8cb0b8ca8))
* StarLancer's editor was Warthog's, and a full client is our Snout ([#1061](https://github.com/OpenReliant/openreliant/issues/1061)) ([9a2ab26](https://github.com/OpenReliant/openreliant/commit/9a2ab265b787b25969951383d09a65bd7ed485d4))
* the website's status says plainly what works ([#1033](https://github.com/OpenReliant/openreliant/issues/1033)) ([7cd642a](https://github.com/OpenReliant/openreliant/commit/7cd642a8e32e1eb27a5018b8fd56018c29470fe9))

## [0.9.0](https://github.com/OpenReliant/openreliant/compare/v0.8.1...v0.9.0) (2026-10-09)


### Features

* a mod's lines of speech play from WAV or MP3 recordings ([#1006](https://github.com/OpenReliant/openreliant/issues/1006)) ([319d5ac](https://github.com/OpenReliant/openreliant/commit/319d5ac07928e5fc53ec4e3b0f749e472ca470f5)), closes [#988](https://github.com/OpenReliant/openreliant/issues/988)
* a spoken briefing plays its movie on the briefing room's screen, without its sound ([#1003](https://github.com/OpenReliant/openreliant/issues/1003)) ([83bf12d](https://github.com/OpenReliant/openreliant/commit/83bf12def43710157f36e4e0e6cdf3c91254860c)), closes [#1002](https://github.com/OpenReliant/openreliant/issues/1002)
* HUD displays place the instruments' parts, and face films keep their size ([#1027](https://github.com/OpenReliant/openreliant/issues/1027)) ([96e4e13](https://github.com/OpenReliant/openreliant/commit/96e4e13b56ab1ac4338e917b9c4b3c6ab61fed10)), closes [#998](https://github.com/OpenReliant/openreliant/issues/998) [#999](https://github.com/OpenReliant/openreliant/issues/999) [#1000](https://github.com/OpenReliant/openreliant/issues/1000) [#1001](https://github.com/OpenReliant/openreliant/issues/1001)
* mods change and add the combat maneuvers, and choose which one a ship flies ([#1026](https://github.com/OpenReliant/openreliant/issues/1026)) ([7074406](https://github.com/OpenReliant/openreliant/commit/70744067a583162579e67755aa9bc364a8d89443)), closes [#1024](https://github.com/OpenReliant/openreliant/issues/1024)
* mods change the KILLBOARD's pilots and the missions they join, leave and sit out ([#1014](https://github.com/OpenReliant/openreliant/issues/1014)) ([0825a20](https://github.com/OpenReliant/openreliant/commit/0825a2006feefe383a6b1d50e5aa2adfc5fa6a7b)), closes [#1008](https://github.com/OpenReliant/openreliant/issues/1008)
* mods set each campaign mission's landing, chapter news and wing pilots ([#1013](https://github.com/OpenReliant/openreliant/issues/1013)) ([57913bc](https://github.com/OpenReliant/openreliant/commit/57913bc7b008abab965cac5085dba71c7275242e)), closes [#1011](https://github.com/OpenReliant/openreliant/issues/1011)
* mods set each campaign mission's report, debriefing and ITAC news ([#1009](https://github.com/OpenReliant/openreliant/issues/1009)) ([7f158a3](https://github.com/OpenReliant/openreliant/commit/7f158a3728bcbcf7fd87fc267dfa8d4cb5b68462)), closes [#984](https://github.com/OpenReliant/openreliant/issues/984)
* mods set each campaign mission's tier, chapter, medal and special cases ([#1007](https://github.com/OpenReliant/openreliant/issues/1007)) ([7d3ec1a](https://github.com/OpenReliant/openreliant/commit/7d3ec1aee068bd7546589d7290be647a96b2f82a)), closes [#983](https://github.com/OpenReliant/openreliant/issues/983)
* mods turn the game's rules for particular missions on and off ([#1012](https://github.com/OpenReliant/openreliant/issues/1012)) ([3b344aa](https://github.com/OpenReliant/openreliant/commit/3b344aa82bee6347f405ac66c23b58092d0400f7)), closes [#985](https://github.com/OpenReliant/openreliant/issues/985)
* openreliant.radio, scripts say lines on the radio ([#991](https://github.com/OpenReliant/openreliant/issues/991)) ([6e38309](https://github.com/OpenReliant/openreliant/commit/6e383093ad8dc5e2d1b471b59171bf6f2741021b)), closes [#981](https://github.com/OpenReliant/openreliant/issues/981)
* records.campaign, the campaign's missions as a list mods can change ([#979](https://github.com/OpenReliant/openreliant/issues/979)) ([220affa](https://github.com/OpenReliant/openreliant/commit/220affa78729a2ce7dcb49602e4f38a4a53d5dc1)), closes [#975](https://github.com/OpenReliant/openreliant/issues/975)
* records.missions, each campaign mission's briefing, carrier, objectives and date ([#989](https://github.com/OpenReliant/openreliant/issues/989)) ([7fa3e26](https://github.com/OpenReliant/openreliant/commit/7fa3e265e897008d4ea377065af4048a504de447)), closes [#976](https://github.com/OpenReliant/openreliant/issues/976)
* scripts list and destroy ships' parts, set the player's target and hold mission commands ([#997](https://github.com/OpenReliant/openreliant/issues/997)) ([2c7e672](https://github.com/OpenReliant/openreliant/commit/2c7e6720c4d6d3e1b24b0f451951488c1ba6d657)), closes [#995](https://github.com/OpenReliant/openreliant/issues/995)
* sltool reads Battlestar Galactica's disc, missions, commands and comms films ([#1018](https://github.com/OpenReliant/openreliant/issues/1018)) ([9ea368b](https://github.com/OpenReliant/openreliant/commit/9ea368b2884ab5e1d4da4fe9a1c1e44b12c1848d))
* sltool reads Star Trek: Invasion's disc, archive, missions and models ([#1016](https://github.com/OpenReliant/openreliant/issues/1016)) ([817cbc4](https://github.com/OpenReliant/openreliant/commit/817cbc41e0b52937a51e31e4910b8583066a7e0c))
* sltool reads the Dreamcast version's disc, text and textures ([#1023](https://github.com/OpenReliant/openreliant/issues/1023)) ([28b5dd5](https://github.com/OpenReliant/openreliant/commit/28b5dd55801ad9efea2679f46165e5cb51b192b0)), closes [#1021](https://github.com/OpenReliant/openreliant/issues/1021)
* world.set_objective, scripts set the state of a mission's objectives ([#992](https://github.com/OpenReliant/openreliant/issues/992)) ([a547832](https://github.com/OpenReliant/openreliant/commit/a5478325247f1ab4e6771775da8c83e8929d0d7b)), closes [#990](https://github.com/OpenReliant/openreliant/issues/990)


### Fixes

* a mission without a table of command flags reaches the players' ships ([#994](https://github.com/OpenReliant/openreliant/issues/994)) ([909b210](https://github.com/OpenReliant/openreliant/commit/909b21027205c3f68f34d39b2a72ee421c07a289)), closes [#993](https://github.com/OpenReliant/openreliant/issues/993)
* losing a campaign mission no longer crashes the game ([#1031](https://github.com/OpenReliant/openreliant/issues/1031)) ([e96feb4](https://github.com/OpenReliant/openreliant/commit/e96feb4cfcc677f2c21d6e9a54f3a0f48a6c2bd5)), closes [#1030](https://github.com/OpenReliant/openreliant/issues/1030)
* sltool shp from-gltf skips a texture whose file is missing ([#1020](https://github.com/OpenReliant/openreliant/issues/1020)) ([ea6ed0f](https://github.com/OpenReliant/openreliant/commit/ea6ed0fd6492d9bf98e30e75c7d4dc288d16eedd)), closes [#1005](https://github.com/OpenReliant/openreliant/issues/1005)


### Documentation

* a Buy Me a Coffee link on the README and the website ([#1029](https://github.com/OpenReliant/openreliant/issues/1029)) ([e5963fe](https://github.com/OpenReliant/openreliant/commit/e5963fe2277cd0c5770c39429831a11a4ed1badf))

## [0.8.1](https://github.com/OpenReliant/openreliant/compare/v0.8.0...v0.8.1) (2026-10-08)


### Fixes

* mods' mission scripts run in a mission started with --mission ([#978](https://github.com/OpenReliant/openreliant/issues/978)) ([c8b7f48](https://github.com/OpenReliant/openreliant/commit/c8b7f4843a408790ff28574ecef104e42bdcd33a))


### Documentation

* the website and the README for 0.8, with the roadmap to 2.0 ([#970](https://github.com/OpenReliant/openreliant/issues/970)) ([4a78b6c](https://github.com/OpenReliant/openreliant/commit/4a78b6c33508e55ccbd3ed57fe9ebf33c1bb6056))

## [0.8.0](https://github.com/OpenReliant/openreliant/compare/v0.7.0...v0.8.0) (2026-10-08)


### ⚠ BREAKING CHANGES

* scripts written for 0.7 need the new names: `color` and `"center"` in styles, `s.color` and `color.glsl` in shaders, `hud.guns.synchronized`, `hud.power.weapons`, `hud.objectives.showing`, `entry.target.object` for `orders.stack`, `on_window_resized`, `e.launcher` in `missile_launch_turret`, `openreliant.options` with `on_option_changed`, the view `"spectator"`, and `I.Combat` in place of `I.Weapons`.

### Features

* a field of view slider, and one UI scale for the display and the pause menu ([#882](https://github.com/OpenReliant/openreliant/issues/882)) ([57c394b](https://github.com/OpenReliant/openreliant/commit/57c394b5bb7e9ddc5d171db07f039449854d98c1)), closes [#262](https://github.com/OpenReliant/openreliant/issues/262) [#246](https://github.com/OpenReliant/openreliant/issues/246)
* a limpet car docks at the Czar, as in mission 11 ([#845](https://github.com/OpenReliant/openreliant/issues/845)) ([ef74a93](https://github.com/OpenReliant/openreliant/commit/ef74a93a9d4af6363c3663077a7605e29a265d62))
* a log file players can attach to a bug report ([#800](https://github.com/OpenReliant/openreliant/issues/800)) ([e3af58d](https://github.com/OpenReliant/openreliant/commit/e3af58de4df94f81126e3222b0aa8d48852119de)), closes [#752](https://github.com/OpenReliant/openreliant/issues/752)
* Avoid Target pitches a ship away from its target while they are on course to collide ([#858](https://github.com/OpenReliant/openreliant/issues/858)) ([2e60e4a](https://github.com/OpenReliant/openreliant/commit/2e60e4a9700525abcf4fd35696ce7d31f696f0fc))
* capital ships throw pieces off as their components are destroyed, as in the original ([#853](https://github.com/OpenReliant/openreliant/issues/853)) ([bace964](https://github.com/OpenReliant/openreliant/commit/bace96485808608c61ef3c5b38d78601bb50b95a))
* each mission starts its random numbers from the clock, as in the original, with --seed to fix them ([#865](https://github.com/OpenReliant/openreliant/issues/865)) ([939273b](https://github.com/OpenReliant/openreliant/commit/939273bc3f065d48682bc3f83596cd0f868d07c2)), closes [#582](https://github.com/OpenReliant/openreliant/issues/582)
* flying through a training hoop posts JumpedThroughHoop ([#843](https://github.com/OpenReliant/openreliant/issues/843)) ([0cb6606](https://github.com/OpenReliant/openreliant/commit/0cb6606c523588d2b817a93eef40304705311116))
* Formation Regroup and Patrol Route fly a flight group in its formation ([#869](https://github.com/OpenReliant/openreliant/issues/869)) ([9d87eee](https://github.com/OpenReliant/openreliant/commit/9d87eee9adb931c2922466c9da52cf46e1b917cb)), closes [#30](https://github.com/OpenReliant/openreliant/issues/30)
* game modes fly their own wing, and scripts name the game's pilots ([#826](https://github.com/OpenReliant/openreliant/issues/826)) ([331ab05](https://github.com/OpenReliant/openreliant/commit/331ab057f1e383b1527572d53f29899b2cd40cc3))
* game modes play like the StarLancer trial's prequel missions ([#822](https://github.com/OpenReliant/openreliant/issues/822)) ([afdb006](https://github.com/OpenReliant/openreliant/commit/afdb006799a81add5330d0de21811ba08f4fe7aa)), closes [#349](https://github.com/OpenReliant/openreliant/issues/349) [#816](https://github.com/OpenReliant/openreliant/issues/816) [#817](https://github.com/OpenReliant/openreliant/issues/817) [#818](https://github.com/OpenReliant/openreliant/issues/818) [#819](https://github.com/OpenReliant/openreliant/issues/819) [#820](https://github.com/OpenReliant/openreliant/issues/820)
* HUD displays replace, move and scale the game's instruments ([#833](https://github.com/OpenReliant/openreliant/issues/833)) ([8685db0](https://github.com/OpenReliant/openreliant/commit/8685db0fc5494c86154c5120a970f66128f1b423)), closes [#793](https://github.com/OpenReliant/openreliant/issues/793)
* HUD scripts read rounds, pairing, subtarget class, flashes, charges and animation steps ([#904](https://github.com/OpenReliant/openreliant/issues/904)) ([cc707c3](https://github.com/OpenReliant/openreliant/commit/cc707c3002e18a5f0e86eb3009588e5310659b08)), closes [#889](https://github.com/OpenReliant/openreliant/issues/889) [#890](https://github.com/OpenReliant/openreliant/issues/890) [#891](https://github.com/OpenReliant/openreliant/issues/891) [#893](https://github.com/OpenReliant/openreliant/issues/893)
* name the campaign's flags ([#802](https://github.com/OpenReliant/openreliant/issues/802)) ([97d3d2a](https://github.com/OpenReliant/openreliant/commit/97d3d2acaaa6891817fb6aaf6688d1cd06b4d8a8)), closes [#381](https://github.com/OpenReliant/openreliant/issues/381)
* names that say what orders 3, 40, 41, 106 and 110 do, and none for 200 ([#967](https://github.com/OpenReliant/openreliant/issues/967)) ([600d6fd](https://github.com/OpenReliant/openreliant/commit/600d6fdfb1603b90a7b5cdbdc018c49c17bf9aba)), closes [#918](https://github.com/OpenReliant/openreliant/issues/918)
* scripts change each ship type's class, and every ship type has a name ([#828](https://github.com/OpenReliant/openreliant/issues/828)) ([deee4cf](https://github.com/OpenReliant/openreliant/commit/deee4cf1525af45eadff33ee9cc7c23ad56a5250))
* scripts read the radar's contacts and the target display ([#866](https://github.com/OpenReliant/openreliant/issues/866)) ([240f075](https://github.com/OpenReliant/openreliant/commit/240f075183abc20bb3fafe91ae30c1b0aad7ca57))
* scripts read the windows and the display's text ([#868](https://github.com/OpenReliant/openreliant/issues/868)) ([30163d9](https://github.com/OpenReliant/openreliant/commit/30163d955177a4a13e5815985c84f3b9ae3748a6)), closes [#832](https://github.com/OpenReliant/openreliant/issues/832)
* scripts read what the cockpit's instruments show, in any view ([#864](https://github.com/OpenReliant/openreliant/issues/864)) ([86aa967](https://github.com/OpenReliant/openreliant/commit/86aa967486e8e0191dbbd572acb8e894a30833f4))
* ships' lights go out and come back on as the missions order, as in the original ([#855](https://github.com/OpenReliant/openreliant/issues/855)) ([88a439c](https://github.com/OpenReliant/openreliant/commit/88a439c615ed098b04588c9b6e51728c945eef2a))
* the Boridin breakaway projects its warp tunnel, as in the original ([#861](https://github.com/OpenReliant/openreliant/issues/861)) ([346941a](https://github.com/OpenReliant/openreliant/commit/346941ae722c531003874c820e28da137d814aa4))
* the Boridin's section breaks away in mission 28, as in the original ([#859](https://github.com/OpenReliant/openreliant/issues/859)) ([b837c40](https://github.com/OpenReliant/openreliant/commit/b837c40159e62ccd1c45f2b35b46d116c161a509))
* the C libraries' messages and memory faults go to the log file ([#848](https://github.com/OpenReliant/openreliant/issues/848)) ([743ce51](https://github.com/OpenReliant/openreliant/commit/743ce517e4c3745ab60ac384925e224923efe042)), closes [#799](https://github.com/OpenReliant/openreliant/issues/799)
* the campaign's last script commands, Foster's last stand among them ([#808](https://github.com/OpenReliant/openreliant/issues/808)) ([ff120c4](https://github.com/OpenReliant/openreliant/commit/ff120c4ea6ee5b3a1e71beff4e4cbf6a09894984)), closes [#281](https://github.com/OpenReliant/openreliant/issues/281)
* the Dark Reign's coil glows, sparks and crackles until it goes ([#897](https://github.com/OpenReliant/openreliant/issues/897)) ([ecdaf4c](https://github.com/OpenReliant/openreliant/commit/ecdaf4c7ec54d8557b544371fd165c7f7fef0173))
* the ion cannons of the Dark Reign, the Boridin and the rogue base fire, as in the original ([#857](https://github.com/OpenReliant/openreliant/issues/857)) ([2aaf1de](https://github.com/OpenReliant/openreliant/commit/2aaf1debcb70b2466b76950c5249aa2893fdfd7a))
* the ITAC's capital ships ([#815](https://github.com/OpenReliant/openreliant/issues/815)) ([4ffcb2b](https://github.com/OpenReliant/openreliant/commit/4ffcb2b022903a648f306556f50fa3e7ed79dd49)), closes [#464](https://github.com/OpenReliant/openreliant/issues/464)
* the ITAC's fighters, squadrons, personnel, KILLBOARD and tooltips ([#814](https://github.com/OpenReliant/openreliant/issues/814)) ([60c8850](https://github.com/OpenReliant/openreliant/commit/60c8850af10243c264db06d8537826a2c7903780)), closes [#518](https://github.com/OpenReliant/openreliant/issues/518) [#463](https://github.com/OpenReliant/openreliant/issues/463) [#465](https://github.com/OpenReliant/openreliant/issues/465) [#466](https://github.com/OpenReliant/openreliant/issues/466) [#467](https://github.com/OpenReliant/openreliant/issues/467) [#468](https://github.com/OpenReliant/openreliant/issues/468)
* the ITAC's NEWS REPORTS ([#809](https://github.com/OpenReliant/openreliant/issues/809)) ([3fedccf](https://github.com/OpenReliant/openreliant/commit/3fedccf876a5b7d55faedb6327d17531c9a0df9e)), closes [#461](https://github.com/OpenReliant/openreliant/issues/461)
* the ITAC's VIDEO REPORTS ([#811](https://github.com/OpenReliant/openreliant/issues/811)) ([513f6f8](https://github.com/OpenReliant/openreliant/commit/513f6f8abab5d2c518c5703c85ae14580af2da30)), closes [#462](https://github.com/OpenReliant/openreliant/issues/462)
* the Krasny splits as a collapsing gate catches it, as in the original ([#852](https://github.com/OpenReliant/openreliant/issues/852)) ([093f71a](https://github.com/OpenReliant/openreliant/commit/093f71ab96fcf9258d2f95f536ad53b8f6940c2a)), closes [#407](https://github.com/OpenReliant/openreliant/issues/407)
* the mission scripts' last single-player commands, WaitForKey's prompt among them ([#840](https://github.com/OpenReliant/openreliant/issues/840)) ([65d0403](https://github.com/OpenReliant/openreliant/commit/65d04030bd199c99d8f67b9fcf95481af1446f6e)), closes [#533](https://github.com/OpenReliant/openreliant/issues/533) [#806](https://github.com/OpenReliant/openreliant/issues/806)
* the player's ship going into the Stalag posts InsideObject, and its turrets fire anywhere ([#854](https://github.com/OpenReliant/openreliant/issues/854)) ([8d73473](https://github.com/OpenReliant/openreliant/commit/8d73473eea7dae60ca0114c3ea9ec481991d171a)), closes [#220](https://github.com/OpenReliant/openreliant/issues/220)
* the player's ship takes the training's missiles in training ([#884](https://github.com/OpenReliant/openreliant/issues/884)) ([32872b8](https://github.com/OpenReliant/openreliant/commit/32872b874365abd24a062221fb560a828ea3d06c)), closes [#876](https://github.com/OpenReliant/openreliant/issues/876)
* the prototype gate's and the Boridin breakaway's cores glow once lit ([#898](https://github.com/OpenReliant/openreliant/issues/898)) ([2d8075d](https://github.com/OpenReliant/openreliant/commit/2d8075d5293cab8b1ad50bfece8482a4f0cea8a0))
* the Ripper burns its thrusters going forward and its back pincers backing up ([#885](https://github.com/OpenReliant/openreliant/issues/885)) ([6b5d22d](https://github.com/OpenReliant/openreliant/commit/6b5d22d523687ae9aae29b983f7a78a1ebcaad14)), closes [#877](https://github.com/OpenReliant/openreliant/issues/877)
* the scripting API's settled names, stable from 0.8 ([#969](https://github.com/OpenReliant/openreliant/issues/969)) ([18a8499](https://github.com/OpenReliant/openreliant/commit/18a849928b97b0fd571a2e398a2ca978496254ae)), closes [#751](https://github.com/OpenReliant/openreliant/issues/751)
* the spectral shields are tuned to the most dangerous gun near the ship ([#846](https://github.com/OpenReliant/openreliant/issues/846)) ([ca1324b](https://github.com/OpenReliant/openreliant/commit/ca1324bc48264fe15f3b2079181d0fd4c0e7285d)), closes [#530](https://github.com/OpenReliant/openreliant/issues/530)
* the story's end after the campaign's last mission ([#803](https://github.com/OpenReliant/openreliant/issues/803)) ([af5d25c](https://github.com/OpenReliant/openreliant/commit/af5d25c2b7c1a3c280b7c6b40e8493b0671f4e07)), closes [#416](https://github.com/OpenReliant/openreliant/issues/416)
* the Ulysses throws off its fin and its top comes away, as in the original ([#849](https://github.com/OpenReliant/openreliant/issues/849)) ([ea6ad7d](https://github.com/OpenReliant/openreliant/commit/ea6ad7d4cee2f25ec4227dc06252172d0fa2e9cc)), closes [#232](https://github.com/OpenReliant/openreliant/issues/232)
* the worm shows alone while the player's ship rides it ([#886](https://github.com/OpenReliant/openreliant/issues/886)) ([eebf3d6](https://github.com/OpenReliant/openreliant/commit/eebf3d6e7067016cf2a085569a48af84e1c604d3)), closes [#878](https://github.com/OpenReliant/openreliant/issues/878)
* write the pilot's profile and fit the Kamov's cockpit in mission 25 ([#805](https://github.com/OpenReliant/openreliant/issues/805)) ([17b95bf](https://github.com/OpenReliant/openreliant/commit/17b95bfdd913e9e5c0987480731048204d6d1b96)), closes [#301](https://github.com/OpenReliant/openreliant/issues/301) [#74](https://github.com/OpenReliant/openreliant/issues/74)


### Fixes

* --watch watches for as long as the run lasts ([#851](https://github.com/OpenReliant/openreliant/issues/851)) ([6654f3e](https://github.com/OpenReliant/openreliant/commit/6654f3ecbae8b8c40d5f9389759b2cde57a9dd87)), closes [#850](https://github.com/OpenReliant/openreliant/issues/850)
* a collapsing gate flickers the second passes of the models it carries too, as in the original ([#867](https://github.com/OpenReliant/openreliant/issues/867)) ([d3d89e1](https://github.com/OpenReliant/openreliant/commit/d3d89e131d5f7748d1ccc9edf3f8c4e24e3e3aeb)), closes [#540](https://github.com/OpenReliant/openreliant/issues/540)
* a frame that fails on the GPU no longer loses the textures it was uploading ([#963](https://github.com/OpenReliant/openreliant/issues/963)) ([ab3e795](https://github.com/OpenReliant/openreliant/commit/ab3e795fd4f1e163be35fbc05aaa18b498453215)), closes [#925](https://github.com/OpenReliant/openreliant/issues/925)
* a gun with a fire rate of 0 or a huge range no longer overflows the tick counts ([#962](https://github.com/OpenReliant/openreliant/issues/962)) ([294fc0d](https://github.com/OpenReliant/openreliant/commit/294fc0d0cacc1e27ceafcb4cf0364f70f52576a8)), closes [#922](https://github.com/OpenReliant/openreliant/issues/922)
* a hit on a component with an out-of-range invulnerability no longer stops the game ([#841](https://github.com/OpenReliant/openreliant/issues/841)) ([410d0a6](https://github.com/OpenReliant/openreliant/commit/410d0a6df011181e87f3ad524f6d0bcdf68f2526)), closes [#538](https://github.com/OpenReliant/openreliant/issues/538)
* a packed mod's campaign keeps its progress under the mode's name ([#824](https://github.com/OpenReliant/openreliant/issues/824)) ([3d5c2ba](https://github.com/OpenReliant/openreliant/commit/3d5c2ba5b0892b84155432244f3d2e1fa44e6e7f))
* a ship's mass, centre and size take in the turrets mounted on it ([#901](https://github.com/OpenReliant/openreliant/issues/901)) ([8c37c10](https://github.com/OpenReliant/openreliant/commit/8c37c1091f56c50ffcfb8e71337071e97d3a20e6)), closes [#896](https://github.com/OpenReliant/openreliant/issues/896)
* asteroids stand still and spare the ships that bump them, as in the original ([#844](https://github.com/OpenReliant/openreliant/issues/844)) ([2074437](https://github.com/OpenReliant/openreliant/commit/207443742a28783d6a629c4c562eb92876f22ede))
* freed images hand their GPU textures back ([#875](https://github.com/OpenReliant/openreliant/issues/875)) ([fb7c5c3](https://github.com/OpenReliant/openreliant/commit/fb7c5c3e13e43b1412c21dd4928a65ef8f56c945)), closes [#874](https://github.com/OpenReliant/openreliant/issues/874)
* in mission 25, the Kamov's schematic is drawn mirrored, as in the original ([#837](https://github.com/OpenReliant/openreliant/issues/837)) ([720e349](https://github.com/OpenReliant/openreliant/commit/720e34941af20ed79e940a5a3dcb54c64fcc8102)), closes [#528](https://github.com/OpenReliant/openreliant/issues/528)
* one outline font drawn at many sizes in a frame keeps every size ([#902](https://github.com/OpenReliant/openreliant/issues/902)) ([0d5cbd7](https://github.com/OpenReliant/openreliant/commit/0d5cbd7584049059e7b074bb7d4399cf2f96cdb2)), closes [#892](https://github.com/OpenReliant/openreliant/issues/892)
* outline fonts free the atlases they outgrow ([#834](https://github.com/OpenReliant/openreliant/issues/834)) ([e7c0004](https://github.com/OpenReliant/openreliant/commit/e7c00040059aa6e509ea14e60adc47718b86e45b)), closes [#830](https://github.com/OpenReliant/openreliant/issues/830)
* quitting with a subtarget picked out lets its copies go ([#903](https://github.com/OpenReliant/openreliant/issues/903)) ([583bd57](https://github.com/OpenReliant/openreliant/commit/583bd57882a636951a1bb972675129dab89a3eb9)), closes [#895](https://github.com/OpenReliant/openreliant/issues/895)
* resetting an object's slot runs its orders' exits, as in the original ([#862](https://github.com/OpenReliant/openreliant/issues/862)) ([a4d3fa7](https://github.com/OpenReliant/openreliant/commit/a4d3fa72b6b1eab672b419a1a183df890c221fd3)), closes [#856](https://github.com/OpenReliant/openreliant/issues/856)
* scripts can't crash the game or reach other mods' globals, and wrapped functions run once ([#961](https://github.com/OpenReliant/openreliant/issues/961)) ([0d31a77](https://github.com/OpenReliant/openreliant/commit/0d31a779b432fc580ebbd8ec0e1d250a9b3b62c5)), closes [#919](https://github.com/OpenReliant/openreliant/issues/919) [#920](https://github.com/OpenReliant/openreliant/issues/920) [#921](https://github.com/OpenReliant/openreliant/issues/921)
* scripts' fonts work over every base font ([#797](https://github.com/OpenReliant/openreliant/issues/797)) ([3e20ea9](https://github.com/OpenReliant/openreliant/commit/3e20ea94e89e4f802a3347f30c9a6f11be0fdbfb)), closes [#796](https://github.com/OpenReliant/openreliant/issues/796)
* Ship Follow Curve ends a path that comes round on itself ([#838](https://github.com/OpenReliant/openreliant/issues/838)) ([7b1e253](https://github.com/OpenReliant/openreliant/commit/7b1e2530a6c20d9c46a8aef9581796959c122397)), closes [#535](https://github.com/OpenReliant/openreliant/issues/535)
* texture uploads start at a multiple of 16 bytes, as Vulkan needs ([#966](https://github.com/OpenReliant/openreliant/issues/966)) ([4972d6b](https://github.com/OpenReliant/openreliant/commit/4972d6b8819751826102f779e4a8875178e28314)), closes [#964](https://github.com/OpenReliant/openreliant/issues/964)
* the missile lock follows the last frame's view, as the original's does ([#835](https://github.com/OpenReliant/openreliant/issues/835)) ([1e40c6e](https://github.com/OpenReliant/openreliant/commit/1e40c6e01883ae353e315daa8c00748c0c203aac)), closes [#292](https://github.com/OpenReliant/openreliant/issues/292)
* the pause menu's images of the display's shapes no longer leak ([#873](https://github.com/OpenReliant/openreliant/issues/873)) ([831b3e6](https://github.com/OpenReliant/openreliant/commit/831b3e6ce42cd21eda157073e3a64acfc1ee3cf4)), closes [#807](https://github.com/OpenReliant/openreliant/issues/807) [#669](https://github.com/OpenReliant/openreliant/issues/669)
* the scripts' picture cache frees pictures that are no longer drawn ([#831](https://github.com/OpenReliant/openreliant/issues/831)) ([171f853](https://github.com/OpenReliant/openreliant/commit/171f85395426bed34a6652ee927a47e172e2ecf5)), closes [#794](https://github.com/OpenReliant/openreliant/issues/794)
* Warp Out's beams are red and fade in from the projector, as in the original ([#863](https://github.com/OpenReliant/openreliant/issues/863)) ([193e4af](https://github.com/OpenReliant/openreliant/commit/193e4aff80607463e944f0bd999cfeae582ae90a)), closes [#860](https://github.com/OpenReliant/openreliant/issues/860)
* window 14 shows the radio's menu, and the docs say nothing opens the frames alone ([#839](https://github.com/OpenReliant/openreliant/issues/839)) ([0933d1f](https://github.com/OpenReliant/openreliant/commit/0933d1fb6880aaa4ecd403fa42af96ef65fec941)), closes [#105](https://github.com/OpenReliant/openreliant/issues/105)


### Documentation

* correct the launch sound, stale gap notes, misnamed addresses and marker spellings ([#912](https://github.com/OpenReliant/openreliant/issues/912)) ([87ed03e](https://github.com/OpenReliant/openreliant/commit/87ed03ef664da032869f007978357cb043575659))
* drop the game mode rank gap, which loadout_ships covers ([#823](https://github.com/OpenReliant/openreliant/issues/823)) ([ae3f858](https://github.com/OpenReliant/openreliant/commit/ae3f85847fc9d21b20befbce29045244123a47b7))
* link the multiplayer gaps to [#55](https://github.com/OpenReliant/openreliant/issues/55) ([#916](https://github.com/OpenReliant/openreliant/issues/916)) ([051ba95](https://github.com/OpenReliant/openreliant/commit/051ba95a9c3f35d3d1978b5bfa798ce5c8aa0581))
* the command catalogue's squad bit, second word and flag ([#847](https://github.com/OpenReliant/openreliant/issues/847)) ([bb4ee16](https://github.com/OpenReliant/openreliant/commit/bb4ee167b08f0afa3a143922378b37f0576fe5a7))
* the format leftovers the triage found answered ([#881](https://github.com/OpenReliant/openreliant/issues/881)) ([237ab2c](https://github.com/OpenReliant/openreliant/commit/237ab2cbcc6dec955bde7cd046ed4ddd93cf99f7)), closes [#10](https://github.com/OpenReliant/openreliant/issues/10) [#13](https://github.com/OpenReliant/openreliant/issues/13) [#82](https://github.com/OpenReliant/openreliant/issues/82)
* the last markers in the colon form ([#914](https://github.com/OpenReliant/openreliant/issues/914)) ([383f2ea](https://github.com/OpenReliant/openreliant/commit/383f2ea91171b258b9d293c9b1c8a646c2b27272))
* the original's editor link, and how OpenReliant will carry it ([#888](https://github.com/OpenReliant/openreliant/issues/888)) ([5502d71](https://github.com/OpenReliant/openreliant/commit/5502d71ff812cd3d66ab80dab1b0323197e40948)), closes [#539](https://github.com/OpenReliant/openreliant/issues/539)
* the other tooltips are the multiplayer screens' ([#825](https://github.com/OpenReliant/openreliant/issues/825)) ([c77d462](https://github.com/OpenReliant/openreliant/commit/c77d46286cdbc1a314678146c163db0da1703b8c))
* Titan's Planet Bombard moves flashes that nothing draws ([#899](https://github.com/OpenReliant/openreliant/issues/899)) ([94ed13a](https://github.com/OpenReliant/openreliant/commit/94ed13a5d516708ecb8e4e1a39c40ae60d17ff20))
* where each kind of script runs in a network game ([#968](https://github.com/OpenReliant/openreliant/issues/968)) ([649942f](https://github.com/OpenReliant/openreliant/commit/649942f3f263c50739d7a42d7b6e6525d389d004)), closes [#960](https://github.com/OpenReliant/openreliant/issues/960)

## [0.7.0](https://github.com/OpenReliant/openreliant/compare/v0.6.5...v0.7.0) (2026-10-07)


### Features

* --part and --watch start a mission's late moments and frame them ([#730](https://github.com/OpenReliant/openreliant/issues/730)) ([ca2c15e](https://github.com/OpenReliant/openreliant/commit/ca2c15ebe756a31222bbff093de1fe92e26d131a))
* --skip-launch starts a mission's frames once the player is out ([#725](https://github.com/OpenReliant/openreliant/issues/725)) ([f7c8514](https://github.com/OpenReliant/openreliant/commit/f7c851458b5423d3e06753e5ceeffa5c6774da69))
* a capital ship's engine exhaust burns the player's ship ([#273](https://github.com/OpenReliant/openreliant/issues/273)) ([da7fdd4](https://github.com/OpenReliant/openreliant/commit/da7fdd43ff332f07347146e1e28cf6f40f856644))
* a component takes damage and is destroyed ([#148](https://github.com/OpenReliant/openreliant/issues/148)) ([185d9c6](https://github.com/OpenReliant/openreliant/commit/185d9c6593339369b0a82cf9d47893ec1e6e8f46))
* a component's destruction ([#227](https://github.com/OpenReliant/openreliant/issues/227)) ([a2f9ec1](https://github.com/OpenReliant/openreliant/commit/a2f9ec147927744977e760b072295cf1efb6efc5))
* a component's hit bursts into orange puffs ([#240](https://github.com/OpenReliant/openreliant/issues/240)) ([52ad22a](https://github.com/OpenReliant/openreliant/commit/52ad22a9bae98886bd799538b497f6a663f66393)), closes [#40](https://github.com/OpenReliant/openreliant/issues/40)
* a field of rocks in the sandbox ([#241](https://github.com/OpenReliant/openreliant/issues/241)) ([563c0fe](https://github.com/OpenReliant/openreliant/commit/563c0fecfba9fd4b7c79b431d96b4b9bea40a387))
* a gun model of its own for a mod's ship type ([#717](https://github.com/OpenReliant/openreliant/issues/717)) ([dc1f590](https://github.com/OpenReliant/openreliant/commit/dc1f59023f2879b5fc3b002bf83883eda57396e3)), closes [#711](https://github.com/OpenReliant/openreliant/issues/711)
* a help page for the command line ([#166](https://github.com/OpenReliant/openreliant/issues/166)) ([e2f9b14](https://github.com/OpenReliant/openreliant/commit/e2f9b14924639798ad03bd828cb06b458a27b79d))
* a mission's end pauses into the menu ([#369](https://github.com/OpenReliant/openreliant/issues/369)) ([e79fc12](https://github.com/OpenReliant/openreliant/commit/e79fc121755bfa1291802e46090219d0a3cfd3d0)), closes [#368](https://github.com/OpenReliant/openreliant/issues/368)
* a mod's scripts offer options the player sets on the mods screen ([#602](https://github.com/OpenReliant/openreliant/issues/602)) ([e5911b3](https://github.com/OpenReliant/openreliant/commit/e5911b3150391e6e5a13eced428804e3ae321f86))
* a mods screen to turn mods on and off, set their load order and refresh the list ([#598](https://github.com/OpenReliant/openreliant/issues/598)) ([c040ccd](https://github.com/OpenReliant/openreliant/commit/c040ccdc1212a1d9961238ebb6951e5aed3d381b))
* a scripting console for modders, and scripts that reload as they're saved ([#594](https://github.com/OpenReliant/openreliant/issues/594)) ([0bb23e5](https://github.com/OpenReliant/openreliant/commit/0bb23e5f024b232d3ff9aa8766f2b1479256fda4))
* a slider and a text option on a mod's options page ([#731](https://github.com/OpenReliant/openreliant/issues/731)) ([441bfad](https://github.com/OpenReliant/openreliant/commit/441bfadee3ca284ffd175c32da6fe145510aa7d1)), closes [#601](https://github.com/OpenReliant/openreliant/issues/601)
* a smooth, crisp sun and lens flares ([#275](https://github.com/OpenReliant/openreliant/issues/275)) ([124466f](https://github.com/OpenReliant/openreliant/commit/124466f226ee0c74a33a4e1fc1bb7d028a3dc376))
* a subtle room between missions, and Enriquez's last word as loud as the narration ([#432](https://github.com/OpenReliant/openreliant/issues/432)) ([2a8b22b](https://github.com/OpenReliant/openreliant/commit/2a8b22b0373dcc2da41936f0bafb00e3cca39013)), closes [#425](https://github.com/OpenReliant/openreliant/issues/425) [#431](https://github.com/OpenReliant/openreliant/issues/431)
* add scripted presentation registries ([#620](https://github.com/OpenReliant/openreliant/issues/620)) ([9193c05](https://github.com/OpenReliant/openreliant/commit/9193c0516a83f5a3a3599b602a1fcd415603b3b0)), closes [#558](https://github.com/OpenReliant/openreliant/issues/558)
* add the first ten missions' missing handlers ([#607](https://github.com/OpenReliant/openreliant/issues/607)) ([33f0c0d](https://github.com/OpenReliant/openreliant/commit/33f0c0da0890ce6bcc345378eea42d0aa0187f91)), closes [#606](https://github.com/OpenReliant/openreliant/issues/606)
* add typed mission source symbols ([#611](https://github.com/OpenReliant/openreliant/issues/611)) ([6c70e13](https://github.com/OpenReliant/openreliant/commit/6c70e139422db4424f7125f8da7a06d3f4de9e81)), closes [#609](https://github.com/OpenReliant/openreliant/issues/609)
* an object lists its model's components ([#147](https://github.com/OpenReliant/openreliant/issues/147)) ([539116b](https://github.com/OpenReliant/openreliant/commit/539116b4ac93e62b27a6060586eac85c649e3dc4))
* blind fire aims the player's shots at the lead cursor ([#251](https://github.com/OpenReliant/openreliant/issues/251)) ([cd47041](https://github.com/OpenReliant/openreliant/commit/cd47041c88e57a58a94574019516df71da30884b)), closes [#183](https://github.com/OpenReliant/openreliant/issues/183)
* blinking lights cast light, and every light shows its lamp ([#126](https://github.com/OpenReliant/openreliant/issues/126)) ([ae7a01b](https://github.com/OpenReliant/openreliant/commit/ae7a01b296689f5ae4f185785bc162d1d9e7ddb0))
* burning wrecks and electric rays ([#235](https://github.com/OpenReliant/openreliant/issues/235)) ([04085dd](https://github.com/OpenReliant/openreliant/commit/04085dd33f941ee29b4a6432a5e1c189c3a6ef07))
* cache mods' compiled shaders, and reload them when saved ([#631](https://github.com/OpenReliant/openreliant/issues/631)) ([c7314a7](https://github.com/OpenReliant/openreliant/commit/c7314a71eefae1bfa86945b5d873b1344423b6bd)), closes [#628](https://github.com/OpenReliant/openreliant/issues/628)
* capital ships split in two ([#230](https://github.com/OpenReliant/openreliant/issues/230)) ([c15bd1d](https://github.com/OpenReliant/openreliant/commit/c15bd1d48d7ae0eb75aede3c25cff3c4bbd8ced1))
* capital ships' shields glow where struck ([#231](https://github.com/OpenReliant/openreliant/issues/231)) ([e8ef948](https://github.com/OpenReliant/openreliant/commit/e8ef948d73d3998bc8e3daa6d8705b37b06f646b)), closes [#179](https://github.com/OpenReliant/openreliant/issues/179)
* compile mod post-effect shaders ([#624](https://github.com/OpenReliant/openreliant/issues/624)) ([6993867](https://github.com/OpenReliant/openreliant/commit/6993867b903505b28baa8f41805aefaaf3b2b682)), closes [#621](https://github.com/OpenReliant/openreliant/issues/621)
* complete the carrier launch styles ([#605](https://github.com/OpenReliant/openreliant/issues/605)) ([8ae76d8](https://github.com/OpenReliant/openreliant/commit/8ae76d8a19e3277b129fef64ba18ab34dcd45523)), closes [#304](https://github.com/OpenReliant/openreliant/issues/304)
* count the pilot's kills ([#189](https://github.com/OpenReliant/openreliant/issues/189)) ([60e59c5](https://github.com/OpenReliant/openreliant/commit/60e59c5c9a0333e8de2a239bb6158bbc763837f5))
* crisper menu text, drawn from the glyphs' coverage ([#424](https://github.com/OpenReliant/openreliant/issues/424)) ([0e2bc13](https://github.com/OpenReliant/openreliant/commit/0e2bc13db1db638764b29d9aaf6b8729e588f3fd)), closes [#410](https://github.com/OpenReliant/openreliant/issues/410)
* draw mod pictures, shapes and fonts in scripts ([#619](https://github.com/OpenReliant/openreliant/issues/619)) ([a8fe8f5](https://github.com/OpenReliant/openreliant/commit/a8fe8f5b027a6da6a586ec7feab69c5bb97c97e1)), closes [#590](https://github.com/OpenReliant/openreliant/issues/590)
* explosion effects: particles, fireballs, debris, shockwaves, break-up and sparks ([#172](https://github.com/OpenReliant/openreliant/issues/172)) ([941e635](https://github.com/OpenReliant/openreliant/commit/941e635c5fea1dc95df90e3a1f6840b2824f4a2b))
* fade fireballs out as they finish ([#200](https://github.com/OpenReliant/openreliant/issues/200)) ([f768c92](https://github.com/OpenReliant/openreliant/commit/f768c920a93894890ce93eac24aa907d3973bac2))
* Find New Target, Escort and Mill ([#315](https://github.com/OpenReliant/openreliant/issues/315)) ([ab6a94b](https://github.com/OpenReliant/openreliant/commit/ab6a94b01f4ec1ef8282289ac8708a268528ce78))
* finish object_move and add knocks ([#121](https://github.com/OpenReliant/openreliant/issues/121)) ([344fb35](https://github.com/OpenReliant/openreliant/commit/344fb3570a95419209863cba770ca31e2abaea7b))
* four more of the scripts' commands, and three more orders ([#482](https://github.com/OpenReliant/openreliant/issues/482)) ([bb75b81](https://github.com/OpenReliant/openreliant/commit/bb75b814cf7afa321ebf6501627a12da17b2798b))
* fuller explosions ([#174](https://github.com/OpenReliant/openreliant/issues/174)) ([9b0a120](https://github.com/OpenReliant/openreliant/commit/9b0a120708cecb675928b45004be16d34955cb95))
* game modes, campaigns and menu screens from mods ([#642](https://github.com/OpenReliant/openreliant/issues/642)) ([df19f49](https://github.com/OpenReliant/openreliant/commit/df19f49b5ec90ab65709334ab62d25174114fb05))
* gamma-correct lighting ([#199](https://github.com/OpenReliant/openreliant/issues/199)) ([97c8429](https://github.com/OpenReliant/openreliant/commit/97c84299a8c4047c9e73c7122ed129d30a5c5202))
* global scripts, and hooks on the game's functions and events ([#583](https://github.com/OpenReliant/openreliant/issues/583)) ([d18eafb](https://github.com/OpenReliant/openreliant/commit/d18eafba202823ca1b1ed7ee3d1157160ac4ec27)), closes [#556](https://github.com/OpenReliant/openreliant/issues/556)
* guns flash at the muzzle as they fire ([#242](https://github.com/OpenReliant/openreliant/issues/242)) ([b683a9c](https://github.com/OpenReliant/openreliant/commit/b683a9c270d983c3cb867137e032cd56fc1b3f0f)), closes [#63](https://github.com/OpenReliant/openreliant/issues/63)
* headings on a mod's options page ([#724](https://github.com/OpenReliant/openreliant/issues/724)) ([737180b](https://github.com/OpenReliant/openreliant/commit/737180b03c5dd67c1da782c98439f95012e06655))
* hitting friends draws Moose's warnings, and destroying one sends the player home ([#385](https://github.com/OpenReliant/openreliant/issues/385)) ([6df33a1](https://github.com/OpenReliant/openreliant/commit/6df33a1fe211f813d3156d2501d9415f241a8290))
* hooks see targets, and hook giving and ending orders ([#732](https://github.com/OpenReliant/openreliant/issues/732)) ([6f950de](https://github.com/OpenReliant/openreliant/commit/6f950de7becb6b9b66a924f9e28c59651f02ee99))
* install the full game from both discs ([#205](https://github.com/OpenReliant/openreliant/issues/205)) ([f7e662d](https://github.com/OpenReliant/openreliant/commit/f7e662ddde9079ec36d5427f1f4e48f6e952df93))
* install the game's files from your discs ([#112](https://github.com/OpenReliant/openreliant/issues/112)) ([60fd69d](https://github.com/OpenReliant/openreliant/commit/60fd69d19cff7d13b28229cf5fe633feb2eca574))
* Instant Action, with the gates, the countdown and its bosses' commands ([#408](https://github.com/OpenReliant/openreliant/issues/408)) ([7f3525a](https://github.com/OpenReliant/openreliant/commit/7f3525a11f969b69bdeb04ea8bdb0bbaff603665)), closes [#399](https://github.com/OpenReliant/openreliant/issues/399) [#382](https://github.com/OpenReliant/openreliant/issues/382)
* interface pictures from mods at any size, and widescreen backgrounds ([#510](https://github.com/OpenReliant/openreliant/issues/510)) ([547aee6](https://github.com/OpenReliant/openreliant/commit/547aee62ab8b33e88ac02579a0e5cf391c7ab4b3))
* joysticks --watch shows every axis and button by its number, in place ([#299](https://github.com/OpenReliant/openreliant/issues/299)) ([53e34b6](https://github.com/OpenReliant/openreliant/commit/53e34b6f3256082937034541821c9085fd6a2e24))
* joysticks and gamepads ([#116](https://github.com/OpenReliant/openreliant/issues/116)) ([8120219](https://github.com/OpenReliant/openreliant/commit/8120219a0ba763868439be217d55e210178971c7))
* KTX2 pictures supercompressed with Zstandard ([#733](https://github.com/OpenReliant/openreliant/issues/733)) ([11579af](https://github.com/OpenReliant/openreliant/commit/11579aff411ec85a1a6786451308de42d59da4ce))
* large mod textures compressed for the GPU, cached, and read from DDS and KTX2 ([#638](https://github.com/OpenReliant/openreliant/issues/638)) ([87621e2](https://github.com/OpenReliant/openreliant/commit/87621e218e2f472a1aa7c9287321ec200e7cefcd))
* light each pixel with the game's own lights ([#125](https://github.com/OpenReliant/openreliant/issues/125)) ([2c1bac4](https://github.com/OpenReliant/openreliant/commit/2c1bac4404701579cf7cd6232690c62426a10e5b))
* load scripts in Luau change the game's records ([#566](https://github.com/OpenReliant/openreliant/issues/566)) ([cec77c9](https://github.com/OpenReliant/openreliant/commit/cec77c932e10429f61adf0c90d260f6a7eae4227)), closes [#555](https://github.com/OpenReliant/openreliant/issues/555)
* materials reflect the sky and the nebula around the ship ([#506](https://github.com/OpenReliant/openreliant/issues/506)) ([cb8301f](https://github.com/OpenReliant/openreliant/commit/cb8301ffb4723835332f76a544507001f3769263))
* menu scripts run in the rooms, the movies and the loading screens ([#734](https://github.com/OpenReliant/openreliant/issues/734)) ([ce79918](https://github.com/OpenReliant/openreliant/commit/ce799182a299b0b942186cc269fa9f8ad561e184))
* missile scripts run on each missile in flight ([#786](https://github.com/OpenReliant/openreliant/issues/786)) ([44258f8](https://github.com/OpenReliant/openreliant/commit/44258f885134d358587795232bd2539997d0b0f9))
* missiles ([#215](https://github.com/OpenReliant/openreliant/issues/215)) ([3044c9d](https://github.com/OpenReliant/openreliant/commit/3044c9da3a1834381e6e4926e4f3b24aa252b98e))
* mission 1's convoy commands, PRIMARY TARGET and the nav pointer ([#313](https://github.com/OpenReliant/openreliant/issues/313)) ([1d42b08](https://github.com/OpenReliant/openreliant/commit/1d42b08bfc0c45ece4b8168b3bf29632a4539c5d))
* missions load and bind as a mission's start does ([#284](https://github.com/OpenReliant/openreliant/issues/284)) ([ee4a103](https://github.com/OpenReliant/openreliant/commit/ee4a1038a0091025c6947005523821f3a6f6d58e))
* mods add guns, missiles and pilots ([#651](https://github.com/OpenReliant/openreliant/issues/651)) ([e743e95](https://github.com/OpenReliant/openreliant/commit/e743e9524e37ff041ab8e38de080fc401179692b))
* mods add ship types, each based on one of the game's ([#647](https://github.com/OpenReliant/openreliant/issues/647)) ([bd0d464](https://github.com/OpenReliant/openreliant/commit/bd0d4649bcb7a0725a18e0f491e0074381907081))
* mods in the game's mods folder replace and add to its files ([#500](https://github.com/OpenReliant/openreliant/issues/500)) ([73f36c9](https://github.com/OpenReliant/openreliant/commit/73f36c94275c6550e639b0f594ee17e2e66271e5))
* mods replace OpenReliant's whole shaders ([#635](https://github.com/OpenReliant/openreliant/issues/635)) ([5ef9b96](https://github.com/OpenReliant/openreliant/commit/5ef9b9677734cef7923f9ebcf95cef8bf642a275)), closes [#630](https://github.com/OpenReliant/openreliant/issues/630) [#559](https://github.com/OpenReliant/openreliant/issues/559)
* mods' 16-bit normal maps keep their precision ([#691](https://github.com/OpenReliant/openreliant/issues/691)) ([42e3716](https://github.com/OpenReliant/openreliant/commit/42e37168b091f7bc1074779a5c2c743d22ed24cf)), closes [#688](https://github.com/OpenReliant/openreliant/issues/688) [#689](https://github.com/OpenReliant/openreliant/issues/689)
* mods' guns fire shots and sounds of their own ([#674](https://github.com/OpenReliant/openreliant/issues/674)) ([db5d5f3](https://github.com/OpenReliant/openreliant/commit/db5d5f3e878cf3db7d530ec193ced8fb1212b7f5)), closes [#648](https://github.com/OpenReliant/openreliant/issues/648)
* mods' pilots have faces and voices of their own ([#676](https://github.com/OpenReliant/openreliant/issues/676)) ([cd533e4](https://github.com/OpenReliant/openreliant/commit/cd533e40c776d5da5bbc9251c26432d329fb37a3)), closes [#650](https://github.com/OpenReliant/openreliant/issues/650)
* mods' player scripts draw post effects on the GPU ([#627](https://github.com/OpenReliant/openreliant/issues/627)) ([a96975b](https://github.com/OpenReliant/openreliant/commit/a96975b4c766ec097e51c82e15c13c73edbbe7f1))
* mods' scripts keep their state with saved games, with timers, storage and file reading ([#593](https://github.com/OpenReliant/openreliant/issues/593)) ([17e6cb4](https://github.com/OpenReliant/openreliant/commit/17e6cb45b7fe1bb9e9d47bf97e494b945358421f))
* mods' ship types have a cockpit, display pictures and engine of their own ([#677](https://github.com/OpenReliant/openreliant/issues/677)) ([8c90042](https://github.com/OpenReliant/openreliant/commit/8c90042a8f5c32ff0ae97cc99278afbd62ccaacc)), closes [#646](https://github.com/OpenReliant/openreliant/issues/646)
* mods' ship types without a base, with their own devices and loadout figures ([#714](https://github.com/OpenReliant/openreliant/issues/714)) ([b16fee0](https://github.com/OpenReliant/openreliant/commit/b16fee0e10020f6b549fe52c6a7bc2c5f62e22e1)), closes [#698](https://github.com/OpenReliant/openreliant/issues/698)
* mods' surface and lighting functions, with a cel-shading example ([#634](https://github.com/OpenReliant/openreliant/issues/634)) ([3a48565](https://github.com/OpenReliant/openreliant/commit/3a4856592521a5303eec63c372faa758d3551a98)), closes [#629](https://github.com/OpenReliant/openreliant/issues/629)
* mods' surface functions make solid surfaces see-through ([#720](https://github.com/OpenReliant/openreliant/issues/720)) ([e234bd7](https://github.com/OpenReliant/openreliant/commit/e234bd7659cee4a0ccbb13bbf759893a6945d1a2)), closes [#632](https://github.com/OpenReliant/openreliant/issues/632)
* mods' surface functions read the frame's size ([#716](https://github.com/OpenReliant/openreliant/issues/716)) ([27bd51e](https://github.com/OpenReliant/openreliant/commit/27bd51e07c82b2830fdff375508f4e5a92d85525)), closes [#668](https://github.com/OpenReliant/openreliant/issues/668)
* mods' textures can glow with emissive maps ([#690](https://github.com/OpenReliant/openreliant/issues/690)) ([853f34f](https://github.com/OpenReliant/openreliant/commit/853f34f3a24769aad1c583d64ae4cbf3d44c0924)), closes [#547](https://github.com/OpenReliant/openreliant/issues/547)
* normal maps shade the ambient light, with specular anti-aliasing ([#548](https://github.com/OpenReliant/openreliant/issues/548)) ([6f2341e](https://github.com/OpenReliant/openreliant/commit/6f2341e2243851a9e9c6124763eaa78c88535b44))
* Object Attach and Toggle Cloak ([#316](https://github.com/OpenReliant/openreliant/issues/316)) ([4c6fb2e](https://github.com/OpenReliant/openreliant/commit/4c6fb2ecf1a0c84604b617b770c6a06320af4c4c))
* object scripts, events and interfaces for mods ([#588](https://github.com/OpenReliant/openreliant/issues/588)) ([c94be45](https://github.com/OpenReliant/openreliant/commit/c94be455fb88ebfe9d77deae1962e7de93f1cbed))
* objects collide, and shove each other ([#145](https://github.com/OpenReliant/openreliant/issues/145)) ([f906227](https://github.com/OpenReliant/openreliant/commit/f9062271b708e3ae5468eb517478f8538745acab))
* objects the orders place glide on between the ticks ([#274](https://github.com/OpenReliant/openreliant/issues/274)) ([98ee211](https://github.com/OpenReliant/openreliant/commit/98ee2112501e143af93052ada12f229653b7c73f))
* openreliant --version ([#204](https://github.com/OpenReliant/openreliant/issues/204)) ([d29c304](https://github.com/OpenReliant/openreliant/commit/d29c304fe9f0a5d3ef4154da381ffbe43fa2bbf5))
* OpenReliant's options kept in starlancer.ini ([#485](https://github.com/OpenReliant/openreliant/issues/485)) ([2c0d255](https://github.com/OpenReliant/openreliant/commit/2c0d255b1f9b63cdb142b96b475f0f553e41606c))
* part animation, drawn between simulation steps ([#128](https://github.com/OpenReliant/openreliant/issues/128)) ([a931f1f](https://github.com/OpenReliant/openreliant/commit/a931f1faccf139eeabded9e582abf87b11a3bb28))
* PERMISSION TO LAND is asked and answered on the radio ([#377](https://github.com/OpenReliant/openreliant/issues/377)) ([ead1615](https://github.com/OpenReliant/openreliant/commit/ead16152daca16dd7986abb0d587877216ff7811))
* physically based materials from mods' normal and material maps ([#505](https://github.com/OpenReliant/openreliant/issues/505)) ([e9910c2](https://github.com/OpenReliant/openreliant/commit/e9910c2a04f6909275bd8cffd08246b89b4de403))
* pick and draw the player's target ([#184](https://github.com/OpenReliant/openreliant/issues/184)) ([56ae68b](https://github.com/OpenReliant/openreliant/commit/56ae68b2d5a15849c24721812d7426f4e0bbbfa0))
* planets are set up as the original sets them up, lit by the sun alone ([#388](https://github.com/OpenReliant/openreliant/issues/388)) ([787a34c](https://github.com/OpenReliant/openreliant/commit/787a34c7896061a510cdce99006b58078fe4423f))
* player and menu scripts that draw over the display and the menus ([#591](https://github.com/OpenReliant/openreliant/issues/591)) ([5c80a2f](https://github.com/OpenReliant/openreliant/commit/5c80a2fcf6212bc46f3298f9b259f5670847e415))
* port the order system and steering ([#142](https://github.com/OpenReliant/openreliant/issues/142)) ([aa775a3](https://github.com/OpenReliant/openreliant/commit/aa775a30932b15281ed784d6336ded858f52e44e))
* register mod-qualified input actions ([#618](https://github.com/OpenReliant/openreliant/issues/618)) ([be32494](https://github.com/OpenReliant/openreliant/commit/be3249443d512f87541200c602c094f1fc9df576)), closes [#617](https://github.com/OpenReliant/openreliant/issues/617)
* register mod-qualified scripted AI orders ([#616](https://github.com/OpenReliant/openreliant/issues/616)) ([9d47fbc](https://github.com/OpenReliant/openreliant/commit/9d47fbcb0a75c69cb816995223e7b65a83455c24)), closes [#615](https://github.com/OpenReliant/openreliant/issues/615)
* saves keep mods' ships and missiles, mods' guns flash their own, and Type. names mods' ships ([#695](https://github.com/OpenReliant/openreliant/issues/695)) ([016f40d](https://github.com/OpenReliant/openreliant/commit/016f40d60046d170159bbc94ad8cb7d7c9513800)), closes [#673](https://github.com/OpenReliant/openreliant/issues/673) [#675](https://github.com/OpenReliant/openreliant/issues/675) [#684](https://github.com/OpenReliant/openreliant/issues/684)
* saving and loading the campaign, in the original's saved games ([#476](https://github.com/OpenReliant/openreliant/issues/476)) ([4edd6e4](https://github.com/OpenReliant/openreliant/commit/4edd6e42b32a2bdc76f1a03dd5eb06468e73c9ac))
* scripts can stop or change the radio's lines ([#680](https://github.com/OpenReliant/openreliant/issues/680)) ([6d2e7bd](https://github.com/OpenReliant/openreliant/commit/6d2e7bd71a113fba0e446ea956d29bc6b0e3b2dc)), closes [#679](https://github.com/OpenReliant/openreliant/issues/679)
* scripts change much more of an object, and read the rest ([#789](https://github.com/OpenReliant/openreliant/issues/789)) ([3a806ee](https://github.com/OpenReliant/openreliant/commit/3a806ee0d751598fd46539f4c4f10cb61966539e)), closes [#787](https://github.com/OpenReliant/openreliant/issues/787)
* scripts hook the mission script's commands and hear of ships close by ([#783](https://github.com/OpenReliant/openreliant/issues/783)) ([c2c8bcb](https://github.com/OpenReliant/openreliant/commit/c2c8bcbfbec805580274ecdc27f6bc7626709878)), closes [#581](https://github.com/OpenReliant/openreliant/issues/581)
* scripts start a ship's launch, from the gate they choose ([#779](https://github.com/OpenReliant/openreliant/issues/779)) ([56e146a](https://github.com/OpenReliant/openreliant/commit/56e146a0b55b3343e875d26ca22bf8b985d5ff4a)), closes [#757](https://github.com/OpenReliant/openreliant/issues/757)
* shadows from the key lights ([#197](https://github.com/OpenReliant/openreliant/issues/197)) ([55686eb](https://github.com/OpenReliant/openreliant/commit/55686ebc7271e4f7ca967c7d82687cfc4ab89c47))
* shield flares and hull hit sounds ([#180](https://github.com/OpenReliant/openreliant/issues/180)) ([dcda937](https://github.com/OpenReliant/openreliant/commit/dcda937b90c6bf90faa70bdb52eaa9be9fa634c4))
* ships are destroyed when their armour runs out ([#169](https://github.com/OpenReliant/openreliant/issues/169)) ([0791403](https://github.com/OpenReliant/openreliant/commit/07914039e227c1927cfed28fe9af5e33d2e07398)), closes [#41](https://github.com/OpenReliant/openreliant/issues/41)
* ships carry the guns their models hold ([#149](https://github.com/OpenReliant/openreliant/issues/149)) ([a2c66c5](https://github.com/OpenReliant/openreliant/commit/a2c66c5c4fd010aded4f5243e548aad47c10630e))
* ships dock at a station's port ([#321](https://github.com/OpenReliant/openreliant/issues/321)) ([9d14cd8](https://github.com/OpenReliant/openreliant/commit/9d14cd8f7e9cc376c061f9112acc7f4fbadee9cd))
* ships fire the guns they carry ([#152](https://github.com/OpenReliant/openreliant/issues/152)) ([a5f9694](https://github.com/OpenReliant/openreliant/commit/a5f9694031bc9e66d55bf15fafb3ea8cf3cb830d))
* ships follow the mission's curves ([#319](https://github.com/OpenReliant/openreliant/issues/319)) ([7994c25](https://github.com/OpenReliant/openreliant/commit/7994c254bfefeb723b8d892a3575207434ebb4d9))
* ships hit a capital ship's hull, and the hit hurts ([#146](https://github.com/OpenReliant/openreliant/issues/146)) ([eade58d](https://github.com/OpenReliant/openreliant/commit/eade58d85527fba31da2f8e03243cd417d6740ec))
* ships jump out and jump in ([#311](https://github.com/OpenReliant/openreliant/issues/311)) ([2bb2dc6](https://github.com/OpenReliant/openreliant/commit/2bb2dc6a177c593301518578216786d16e71e988))
* ships launch from the Reliant, and the commands mission 1's launch needs ([#306](https://github.com/OpenReliant/openreliant/issues/306)) ([fe4022e](https://github.com/OpenReliant/openreliant/commit/fe4022e55313449fa1ad55bebc65ec9c554dc548))
* shots fly, hit, and are drawn as the game draws them ([#156](https://github.com/OpenReliant/openreliant/issues/156)) ([a2b59f5](https://github.com/OpenReliant/openreliant/commit/a2b59f59babd1bf1bdb5005edcd18931d2fee9f3))
* shots strike the parts of capital ships ([#222](https://github.com/OpenReliant/openreliant/issues/222)) ([9773acc](https://github.com/OpenReliant/openreliant/commit/9773acc5ce8bf41a2baac6e739fe49b36dfb756e))
* sltool builds mods' models from glTF, with their materials' maps ([#699](https://github.com/OpenReliant/openreliant/issues/699)) ([1977f21](https://github.com/OpenReliant/openreliant/commit/1977f213a1ea778011c5def07136fe411f33a343)), closes [#359](https://github.com/OpenReliant/openreliant/issues/359)
* sltool builds mods' models from OBJ, and the teapot ships as an example ([#681](https://github.com/OpenReliant/openreliant/issues/681)) ([07eacda](https://github.com/OpenReliant/openreliant/commit/07eacdaf21f1a5478be93b049e10bfe24166b202))
* sltool fm8 encode makes face films for mods ([#728](https://github.com/OpenReliant/openreliant/issues/728)) ([d12ebe7](https://github.com/OpenReliant/openreliant/commit/d12ebe7ccd46f4d6f78beadcdd9006d48eb6db02)), closes [#353](https://github.com/OpenReliant/openreliant/issues/353)
* sltool hog pack, with a RefPack encoder that keeps to the game's in-place expansion ([#429](https://github.com/OpenReliant/openreliant/issues/429)) ([d2553e5](https://github.com/OpenReliant/openreliant/commit/d2553e5bfaed5a2e068a6fb52567a54e7ff1fbc4))
* sltool shp gltf exports a model as glTF for modelling tools ([#735](https://github.com/OpenReliant/openreliant/issues/735)) ([051327d](https://github.com/OpenReliant/openreliant/commit/051327d3f83d311d378518a57c6c27c163d84b65))
* sltool speech encode makes radio lines for mods ([#729](https://github.com/OpenReliant/openreliant/issues/729)) ([d6f8b9f](https://github.com/OpenReliant/openreliant/commit/d6f8b9fbd1655cce62c174f522b348ecb388f6e5)), closes [#351](https://github.com/OpenReliant/openreliant/issues/351)
* smoke and fireballs from damaged ships ([#193](https://github.com/OpenReliant/openreliant/issues/193)) ([51f741b](https://github.com/OpenReliant/openreliant/commit/51f741bf8728aacfe631215d22518392b9e4bfcc))
* smooth explosion effects between ticks ([#175](https://github.com/OpenReliant/openreliant/issues/175)) ([59541e9](https://github.com/OpenReliant/openreliant/commit/59541e9ba10962cee35597d8c241ba1fa171f47b))
* sound through OpenAL Soft, with HRTF, reverbs and a master bus ([#165](https://github.com/OpenReliant/openreliant/issues/165)) ([7a2ddb0](https://github.com/OpenReliant/openreliant/commit/7a2ddb0139886cd3f4b603511faeaacc17ae9f6f))
* sound, faithful to the original, through SDL3 ([#163](https://github.com/OpenReliant/openreliant/issues/163)) ([ab06271](https://github.com/OpenReliant/openreliant/commit/ab062719d5912995a37022eef0d4ff8e0b6c45df))
* steering by the mouse ([#276](https://github.com/OpenReliant/openreliant/issues/276)) ([7ab1e92](https://github.com/OpenReliant/openreliant/commit/7ab1e92bb3bdb3ec6e49397b1f34aa2d41687c8f))
* textures from mods as PNG pictures at any size ([#504](https://github.com/OpenReliant/openreliant/issues/504)) ([cad93f8](https://github.com/OpenReliant/openreliant/commit/cad93f8c0156cae13c7f9c757d2bbee7b7a48c0d))
* the 0 key saves a screenshot in flight, and O in the briefing, as PNG files ([#438](https://github.com/OpenReliant/openreliant/issues/438)) ([00a1489](https://github.com/OpenReliant/openreliant/commit/00a14897621319afcef7cd68d1eb3274c59450b5))
* the AI tests its course against a ship's parts, and pulls out of a component by its firing arc ([#387](https://github.com/OpenReliant/openreliant/issues/387)) ([5de906b](https://github.com/OpenReliant/openreliant/commit/5de906b28c1143d30aaafdd9987ce8d9e19553d0))
* the AI's avoidance ([#217](https://github.com/OpenReliant/openreliant/issues/217)) ([cbb59fe](https://github.com/OpenReliant/openreliant/commit/cbb59fefb092e7832bf6e55081ee880e5e671a54))
* the bananas example ships its banana, built from OBJ ([#682](https://github.com/OpenReliant/openreliant/issues/682)) ([a35bdda](https://github.com/OpenReliant/openreliant/commit/a35bdda78cc53464db5c571f2b7e9a338c43fd4f))
* the briefing, from the briefing room's door to Enriquez's last word ([#426](https://github.com/OpenReliant/openreliant/issues/426)) ([bdebf75](https://github.com/OpenReliant/openreliant/commit/bdebf755f1e368ae64ac83e064d0f4e7c1b750e3))
* the campaign goes on after a mission, and a lost one turns to the restart screen ([#458](https://github.com/OpenReliant/openreliant/issues/458)) ([b3b3fd6](https://github.com/OpenReliant/openreliant/commit/b3b3fd631620daedd7977cf2814269f01bc66e3a)), closes [#440](https://github.com/OpenReliant/openreliant/issues/440)
* the CD player, with each carrier's list of the game's music ([#516](https://github.com/OpenReliant/openreliant/issues/516)) ([1e6783a](https://github.com/OpenReliant/openreliant/commit/1e6783acd06c02107617286cbcedb84a01d14760)), closes [#422](https://github.com/OpenReliant/openreliant/issues/422)
* the chase view's sight, blind fire mark and target pointer ([#260](https://github.com/OpenReliant/openreliant/issues/260)) ([f2765db](https://github.com/OpenReliant/openreliant/commit/f2765db35736ad8d1656dafb51bccef731f55406)), closes [#182](https://github.com/OpenReliant/openreliant/issues/182)
* the cloak ([#267](https://github.com/OpenReliant/openreliant/issues/267)) ([636de88](https://github.com/OpenReliant/openreliant/commit/636de8882530e9af82572057881359aa0728d779))
* the controller rumbles with the game's force feedback ([#245](https://github.com/OpenReliant/openreliant/issues/245)) ([ce9f27d](https://github.com/OpenReliant/openreliant/commit/ce9f27df2b1c7786f96555d7c1f28d6ec40d3484)), closes [#83](https://github.com/OpenReliant/openreliant/issues/83) [#118](https://github.com/OpenReliant/openreliant/issues/118)
* the crew in the rooms, with their lines ([#519](https://github.com/OpenReliant/openreliant/issues/519)) ([cd7487f](https://github.com/OpenReliant/openreliant/commit/cd7487f06c7ee7671c4c82a4a5a2102517b28c8f)), closes [#418](https://github.com/OpenReliant/openreliant/issues/418)
* the damage window shows the weapons, engines and shields ([#255](https://github.com/OpenReliant/openreliant/issues/255)) ([08d4912](https://github.com/OpenReliant/openreliant/commit/08d49124bc10925f999c6dec69c0b0aa535f53b1)), closes [#96](https://github.com/OpenReliant/openreliant/issues/96)
* the default bindings from DEFAULT.TXT, as the original reads them ([#522](https://github.com/OpenReliant/openreliant/issues/522)) ([a1cdcaa](https://github.com/OpenReliant/openreliant/commit/a1cdcaa6a1c76d8c22f85e30e878a3e946de3539)), closes [#488](https://github.com/OpenReliant/openreliant/issues/488)
* the director's camera flies the mission's curves ([#318](https://github.com/OpenReliant/openreliant/issues/318)) ([d57726d](https://github.com/OpenReliant/openreliant/commit/d57726d07ff32539f935e6d7af229486af0b4add))
* the display shakes and the view reddens as the player is hit ([#259](https://github.com/OpenReliant/openreliant/issues/259)) ([00fa29b](https://github.com/OpenReliant/openreliant/commit/00fa29b4604d5f87fad7d91f0ec0d6519f44beed)), closes [#236](https://github.com/OpenReliant/openreliant/issues/236)
* the display's sounds for its windows, keys and warnings ([#258](https://github.com/OpenReliant/openreliant/issues/258)) ([b5ab30f](https://github.com/OpenReliant/openreliant/commit/b5ab30f185e5bb2ce7554779d520e4c0c02eb206))
* the escort point's marker ([#372](https://github.com/OpenReliant/openreliant/issues/372)) ([aed76b1](https://github.com/OpenReliant/openreliant/commit/aed76b1af10a3a3b57d2362a01b0ba7f6ce5b8b8)), closes [#312](https://github.com/OpenReliant/openreliant/issues/312)
* the Fight order and its combat maneuvers ([#177](https://github.com/OpenReliant/openreliant/issues/177)) ([10a199e](https://github.com/OpenReliant/openreliant/commit/10a199e91dd80c44f96f6f20f1ccc3f3c7069f91))
* the game opens in the front end's main menu ([#405](https://github.com/OpenReliant/openreliant/issues/405)) ([bc2625f](https://github.com/OpenReliant/openreliant/commit/bc2625f8aa62e0a92bd35f9d37b7e49128f7a72c))
* the game's variables start as a new campaign's, and those mission 1 uses are named ([#383](https://github.com/OpenReliant/openreliant/issues/383)) ([8bba5b5](https://github.com/OpenReliant/openreliant/commit/8bba5b5be5366c65b30e277ce64c6640124b7818))
* the graphics on the VIDEO tab, ORIGINAL or MODERN, with their options in a list ([#525](https://github.com/OpenReliant/openreliant/issues/525)) ([2672ace](https://github.com/OpenReliant/openreliant/commit/2672acebfd7d24409831355b64100f2b46bfe2ff))
* the gunnery display and choosing the guns ([#247](https://github.com/OpenReliant/openreliant/issues/247)) ([2177fed](https://github.com/OpenReliant/openreliant/commit/2177fed6ec624850039a3febef0d502af3a88731)), closes [#92](https://github.com/OpenReliant/openreliant/issues/92)
* the hangar, landing and chapter movies, from the discs' archives ([#417](https://github.com/OpenReliant/openreliant/issues/417)) ([414f1c0](https://github.com/OpenReliant/openreliant/commit/414f1c025699aa0631bd05d0aadbf3539f8c1d67))
* the interface's text in outline fonts, drawn at the window's resolution ([#521](https://github.com/OpenReliant/openreliant/issues/521)) ([32c7cea](https://github.com/OpenReliant/openreliant/commit/32c7cea35617770110485810f8a8fa7c07fa957a)), closes [#508](https://github.com/OpenReliant/openreliant/issues/508)
* the ITAC, with the debriefing after each mission of the campaign ([#469](https://github.com/OpenReliant/openreliant/issues/469)) ([1bd3ad4](https://github.com/OpenReliant/openreliant/commit/1bd3ad44dd68454263b2702b7a42a9ee737ef61b))
* the Kamov's LAUNCH MISSILE lets its torpedoes go, and a quality pass over launching ([#626](https://github.com/OpenReliant/openreliant/issues/626)) ([387c60c](https://github.com/OpenReliant/openreliant/commit/387c60cf025cc0b2a26c1e1d5735f9c487ab4621))
* the keys named as the keyboard's layout names them ([#523](https://github.com/OpenReliant/openreliant/issues/523)) ([67cd20a](https://github.com/OpenReliant/openreliant/commit/67cd20a6697d47a6cc1174327b93f2f8ca24fe8f)), closes [#489](https://github.com/OpenReliant/openreliant/issues/489)
* the last commands missions 4 and 5 run, and steady lights that shine as real lights ([#543](https://github.com/OpenReliant/openreliant/issues/543)) ([3b996f9](https://github.com/OpenReliant/openreliant/commit/3b996f92134ccc3b8aa40fbfa684271368a803d3))
* the launch's hangar keeps the ship on its retainer, rings, and flashes its beacons on it ([#343](https://github.com/OpenReliant/openreliant/issues/343)) ([127d3ab](https://github.com/OpenReliant/openreliant/commit/127d3aba4759b98d038e32a81ceb0d152362b599))
* the levels of detail reach as far as the high setting's, and the finer ones further ([#224](https://github.com/OpenReliant/openreliant/issues/224)) ([fe134e8](https://github.com/OpenReliant/openreliant/commit/fe134e8c2e8498f50b6c1e0d97728fdf6e322bd9))
* the loading screens as the game starts and before each mission ([#409](https://github.com/OpenReliant/openreliant/issues/409)) ([617a1df](https://github.com/OpenReliant/openreliant/commit/617a1df11755057354e03776e30380184f7d1ef7)), closes [#402](https://github.com/OpenReliant/openreliant/issues/402)
* the loadout makes the green and red copies of mods' textures ([#665](https://github.com/OpenReliant/openreliant/issues/665)) ([d1660af](https://github.com/OpenReliant/openreliant/commit/d1660af5bc364f542b1a88b763b5927e521b709d)), closes [#664](https://github.com/OpenReliant/openreliant/issues/664)
* the loadout offers the mods' missiles ([#672](https://github.com/OpenReliant/openreliant/issues/672)) ([1f3f113](https://github.com/OpenReliant/openreliant/commit/1f3f1132646a4f576a140b4eab38c23823272e2e)), closes [#649](https://github.com/OpenReliant/openreliant/issues/649)
* the loadout offers the mods' ship types ([#683](https://github.com/OpenReliant/openreliant/issues/683)) ([587fc7c](https://github.com/OpenReliant/openreliant/commit/587fc7c249d35dc884c61faf469466b98dc36b07)), closes [#678](https://github.com/OpenReliant/openreliant/issues/678)
* the loadout offers the ships the pilot has earned, and the mission is flown in the one chosen ([#449](https://github.com/OpenReliant/openreliant/issues/449)) ([0d84409](https://github.com/OpenReliant/openreliant/commit/0d844098c2f0be6d012f3c64371cf15118f58507))
* the loadout's internal guns view, the ship turning into its guns as a glowing plane sweeps across it ([#456](https://github.com/OpenReliant/openreliant/issues/456)) ([7b95d4e](https://github.com/OpenReliant/openreliant/commit/7b95d4e48dd08975927f088bceee0a7281e6cfa9)), closes [#448](https://github.com/OpenReliant/openreliant/issues/448) [#44](https://github.com/OpenReliant/openreliant/issues/44)
* the loadout's missile page hangs missiles on the ship, and the mission is flown with them ([#450](https://github.com/OpenReliant/openreliant/issues/450)) ([30bffa7](https://github.com/OpenReliant/openreliant/commit/30bffa70137569a9de4bdab7d6d0e0e17a00eeb8)), closes [#447](https://github.com/OpenReliant/openreliant/issues/447)
* the loadout's ships and missiles are drawn as a hologram ([#667](https://github.com/OpenReliant/openreliant/issues/667)) ([c2c387b](https://github.com/OpenReliant/openreliant/commit/c2c387b281223c423c2c2676b0d5663f884fafc8)), closes [#666](https://github.com/OpenReliant/openreliant/issues/666)
* the locker, with the pilot's medals and ribbons ([#517](https://github.com/OpenReliant/openreliant/issues/517)) ([fdbfc0c](https://github.com/OpenReliant/openreliant/commit/fdbfc0ce5c1a32f093ebf7e5d6d18637de12868f)), closes [#421](https://github.com/OpenReliant/openreliant/issues/421)
* the missile window ([#216](https://github.com/OpenReliant/openreliant/issues/216)) ([41a493b](https://github.com/OpenReliant/openreliant/commit/41a493bff77e2eb9d2739e3fda5a441dbdc91119))
* the mission's events fire its triggers ([#308](https://github.com/OpenReliant/openreliant/issues/308)) ([6cf624b](https://github.com/OpenReliant/openreliant/commit/6cf624b32391142d888e97de0f9acdd79e1eba71))
* the mission's sun and nebula markers aim the sun, the lights and the nebula ([#384](https://github.com/OpenReliant/openreliant/issues/384)) ([b523cf5](https://github.com/OpenReliant/openreliant/commit/b523cf5a534b8a2df6794613b9bf73a7ebf6aafa))
* the mods screen shows a mod's conflicts and the mods it needs ([#791](https://github.com/OpenReliant/openreliant/issues/791)) ([2fbec20](https://github.com/OpenReliant/openreliant/commit/2fbec20411e54366f80dea43537388454e20caa5)), closes [#497](https://github.com/OpenReliant/openreliant/issues/497)
* the mods screen shows a mod's thumbnail, and a damaged archive ([#780](https://github.com/OpenReliant/openreliant/issues/780)) ([2de6d8d](https://github.com/OpenReliant/openreliant/commit/2de6d8d16fd0e75db9ffacb7a25718d3bb66eb6c))
* the movies, played by FFmpeg's Bink decoders ([#415](https://github.com/OpenReliant/openreliant/issues/415)) ([a0ff175](https://github.com/OpenReliant/openreliant/commit/a0ff175ea7edd648985bca64198db61b01d7fb54))
* the nebulae are magnified smoothly ([#345](https://github.com/OpenReliant/openreliant/issues/345)) ([f61355f](https://github.com/OpenReliant/openreliant/commit/f61355fc2f2704c3f125047f5952013efd11b2d9))
* the Nova Cannon charges and strikes ([#250](https://github.com/OpenReliant/openreliant/issues/250)) ([c719f50](https://github.com/OpenReliant/openreliant/commit/c719f50d1635e329504708d22b00fe176ce4ab77))
* the object array, with the Reliant and a Coalition wing in the sandbox ([#137](https://github.com/OpenReliant/openreliant/issues/137)) ([fc725bf](https://github.com/OpenReliant/openreliant/commit/fc725bfa46288d16c6281da16181a198659d6638))
* the objectives window shows the objectives and pages through them ([#379](https://github.com/OpenReliant/openreliant/issues/379)) ([3efa337](https://github.com/OpenReliant/openreliant/commit/3efa33766ef2fca82cad781b2281feb70c1442d0))
* the original's texture detail, graphic detail and light maps, in the VIDEO tab's list ([#527](https://github.com/OpenReliant/openreliant/issues/527)) ([6fe8933](https://github.com/OpenReliant/openreliant/commit/6fe89333fb24ee11200264769429b75fce0c4fce))
* the pause menu ([#212](https://github.com/OpenReliant/openreliant/issues/212)) ([8fc47a1](https://github.com/OpenReliant/openreliant/commit/8fc47a1a39be74811aaf33f97838fa02dfef021e))
* the pilot ejects, and is rescued, captured or shot down ([#270](https://github.com/OpenReliant/openreliant/issues/270)) ([522328a](https://github.com/OpenReliant/openreliant/commit/522328adb51effbab3e1b70678f134dd86794808))
* the pilot roster, with its call signs and SET GAME DIFFICULTY ([#413](https://github.com/OpenReliant/openreliant/issues/413)) ([feed66d](https://github.com/OpenReliant/openreliant/commit/feed66d7706bcec2e345aa72e6755d3fb778dc9b)), closes [#397](https://github.com/OpenReliant/openreliant/issues/397)
* the pilots speak by themselves on the radio ([#378](https://github.com/OpenReliant/openreliant/issues/378)) ([f804423](https://github.com/OpenReliant/openreliant/commit/f804423d8a5bdce0eb8a34341ed5266d892fbf09))
* the pilots' face films decode ([#354](https://github.com/OpenReliant/openreliant/issues/354)) ([ee948ad](https://github.com/OpenReliant/openreliant/commit/ee948ad7bd6a165e4f3363c875365c73e643cabc))
* the planets' atmospheres glow round their rims as a haze ([#348](https://github.com/OpenReliant/openreliant/issues/348)) ([4ec95a7](https://github.com/OpenReliant/openreliant/commit/4ec95a7fd30b0804957045070df556f3f963fe31))
* the player's ship lands on the Reliant ([#350](https://github.com/OpenReliant/openreliant/issues/350)) ([3780a1a](https://github.com/OpenReliant/openreliant/commit/3780a1aabb85396a574b599916121a15ee0ab11a))
* the power distribution ([#124](https://github.com/OpenReliant/openreliant/issues/124)) ([7231d46](https://github.com/OpenReliant/openreliant/commit/7231d468487bb670024e5f2bea9785e880d0ab2d))
* the radar's contacts ([#190](https://github.com/OpenReliant/openreliant/issues/190)) ([d2fcdd5](https://github.com/OpenReliant/openreliant/commit/d2fcdd5dca370ea1511769a707d913f583d66c3d))
* the radio's lines are heard ([#352](https://github.com/OpenReliant/openreliant/issues/352)) ([5568003](https://github.com/OpenReliant/openreliant/commit/55680035f525b89d67551a4577d268033bbb608a))
* the radio's menu pages to the wingmen, the enemy and the base ([#386](https://github.com/OpenReliant/openreliant/issues/386)) ([73c9c17](https://github.com/OpenReliant/openreliant/commit/73c9c170675a6013bd04786ce4a9ef6a687b2d13))
* the radio's window shows the speaker's face ([#356](https://github.com/OpenReliant/openreliant/issues/356)) ([3cab6c6](https://github.com/OpenReliant/openreliant/commit/3cab6c6c223b3e9fc237b1b07620ec5d1747b806))
* the Reliant's rooms, with a new pilot's induction, the news and the in-game options ([#423](https://github.com/OpenReliant/openreliant/issues/423)) ([c5d958e](https://github.com/OpenReliant/openreliant/commit/c5d958eef6cb6289e25daa5b4b0ff3fbec2c7634)), closes [#398](https://github.com/OpenReliant/openreliant/issues/398)
* the rest of the explosions ([#261](https://github.com/OpenReliant/openreliant/issues/261)) ([f368a31](https://github.com/OpenReliant/openreliant/commit/f368a31691fa77f7170736c0c1b47b5f367a169f))
* the Ripper lifts cargo pods onto the Mammoth ([#325](https://github.com/OpenReliant/openreliant/issues/325)) ([98d294d](https://github.com/OpenReliant/openreliant/commit/98d294dcde08b76498b9bd589e5351a1cb0d7845))
* the Ripper's pod glides between the ticks, and the tractor beams glow ([#344](https://github.com/OpenReliant/openreliant/issues/344)) ([840b2ab](https://github.com/OpenReliant/openreliant/commit/840b2abae732a6d730bf9b0b234a30bcbb5f5bb4))
* the sandbox is mission 0, a mission file played through the mission's start ([#302](https://github.com/OpenReliant/openreliant/issues/302)) ([8f9a795](https://github.com/OpenReliant/openreliant/commit/8f9a795719230406191279ddd325dc6fa0f3f649))
* the Scanner and Fire commands ([#534](https://github.com/OpenReliant/openreliant/issues/534)) ([22dc480](https://github.com/OpenReliant/openreliant/commit/22dc480ded3b641f098788f4e0989119bcdc11ac))
* the screen's flash and bodies among the burning bits ([#237](https://github.com/OpenReliant/openreliant/issues/237)) ([8234872](https://github.com/OpenReliant/openreliant/commit/8234872751ae28f583b0de4aa5dbf6e1d94f5ded))
* the script VM runs a mission's threads, calls, clock and timers ([#296](https://github.com/OpenReliant/openreliant/issues/296)) ([63192ab](https://github.com/OpenReliant/openreliant/commit/63192ab0c3f30dba4290032223328fb2c6456209))
* the scripting console comes up in the Reliant's rooms and the briefing ([#781](https://github.com/OpenReliant/openreliant/issues/781)) ([450962e](https://github.com/OpenReliant/openreliant/commit/450962e2a34fa68fccb54387b7743c2c2bff45e6)), closes [#589](https://github.com/OpenReliant/openreliant/issues/589)
* the settings screen with its controls, from GAME OPTIONS, the in-game options, the pause menu and F1 ([#490](https://github.com/OpenReliant/openreliant/issues/490)) ([eb37e7a](https://github.com/OpenReliant/openreliant/commit/eb37e7a6e9332876063fffcb3c859c5836016b45))
* the settings screen's AUDIO tab, with OpenReliant's sound options ([#492](https://github.com/OpenReliant/openreliant/issues/492)) ([280db05](https://github.com/OpenReliant/openreliant/commit/280db056e7c5ac333b7e70768b009a69e511cf2b))
* the settings screen's VIDEO and GRAPHICS tabs, and the brightness ([#494](https://github.com/OpenReliant/openreliant/issues/494)) ([898b73c](https://github.com/OpenReliant/openreliant/commit/898b73c45051e09bf9c07812e569c4f31f8768e2))
* the simulator pod, with its training missions and Instant Action ([#513](https://github.com/OpenReliant/openreliant/issues/513)) ([ebbffff](https://github.com/OpenReliant/openreliant/commit/ebbfffff2e139f7317650e5b29f48f7ee49969b4))
* the system's pointer hides in full screen, and once it rests over the window ([#439](https://github.com/OpenReliant/openreliant/issues/439)) ([1bf742e](https://github.com/OpenReliant/openreliant/commit/1bf742ede4b6ce2ca0b7740dabaa1eff752b15eb)), closes [#433](https://github.com/OpenReliant/openreliant/issues/433)
* the target display and the ship status indicator's armour ([#188](https://github.com/OpenReliant/openreliant/issues/188)) ([5f2fc17](https://github.com/OpenReliant/openreliant/commit/5f2fc17ddde550c103402019fc9fd3211b981caf))
* the trent example replaces Moose's face films and renames him ([#743](https://github.com/OpenReliant/openreliant/issues/743)) ([d6ca09d](https://github.com/OpenReliant/openreliant/commit/d6ca09d25776bfae75538be14e76b3c9d55663c9)), closes [#742](https://github.com/OpenReliant/openreliant/issues/742)
* the turrets ([#221](https://github.com/OpenReliant/openreliant/issues/221)) ([9e5d1ff](https://github.com/OpenReliant/openreliant/commit/9e5d1ffdbeb4151ef3d2fec9fceef45baa97f35e))
* the util and orders packages for mods' scripts ([#595](https://github.com/OpenReliant/openreliant/issues/595)) ([ea64cd5](https://github.com/OpenReliant/openreliant/commit/ea64cd5958a954e49c35642db8e46d70d1b023ab))
* the wing status window, and wingmen in the sandbox ([#257](https://github.com/OpenReliant/openreliant/issues/257)) ([48a1a7b](https://github.com/OpenReliant/openreliant/commit/48a1a7b185989d1f690374228a2d98764af4ae7b)), closes [#100](https://github.com/OpenReliant/openreliant/issues/100)
* the wingmen answer ATTACK MY TARGET, BACK OFF and HELP ME ([#380](https://github.com/OpenReliant/openreliant/issues/380)) ([52d7d6e](https://github.com/OpenReliant/openreliant/commit/52d7d6ec78672cc8d352903e75658b9ca1bc6255))
* turret scripts run on each turret of each ship ([#790](https://github.com/OpenReliant/openreliant/issues/790)) ([d27d639](https://github.com/OpenReliant/openreliant/commit/d27d639946a8b7003e199ba6fd2e9c092c857537)), closes [#587](https://github.com/OpenReliant/openreliant/issues/587)
* vfs.read reads the game folder's loose files, such as the missions and the music ([#603](https://github.com/OpenReliant/openreliant/issues/603)) ([8320ae2](https://github.com/OpenReliant/openreliant/commit/8320ae2b08fceb369e3bacaeeece711f645bfd46))
* what a jump shows: its trails, lights, burst and flare ([#375](https://github.com/OpenReliant/openreliant/issues/375)) ([85c1fe5](https://github.com/OpenReliant/openreliant/commit/85c1fe5e9fafd329e1f2aa3dba0c57a6b7aa5f11))
* write mission files and assemble their scripts ([#286](https://github.com/OpenReliant/openreliant/issues/286)) ([88ef23c](https://github.com/OpenReliant/openreliant/commit/88ef23c37fad77e027e243ac7ca199a81ac7b1c5))
* write SHP models, and check that each comes back the same ([#474](https://github.com/OpenReliant/openreliant/issues/474)) ([fd480a8](https://github.com/OpenReliant/openreliant/commit/fd480a8510c02be5809f09f0dca1431dd3ef3ebc))


### Fixes

* --part and --watch prefer a whole name, and the docs catch up ([#736](https://github.com/OpenReliant/openreliant/issues/736)) ([fc8e280](https://github.com/OpenReliant/openreliant/commit/fc8e2801474e38838b059140c42a78d2df56a751))
* a front end screen is entered before its first frame is drawn, without a flash ([#457](https://github.com/OpenReliant/openreliant/issues/457)) ([ca4f1b7](https://github.com/OpenReliant/openreliant/commit/ca4f1b7bb1bb00af9a7603dc2bf5091a864d56ec)), closes [#453](https://github.com/OpenReliant/openreliant/issues/453)
* a gamepad works with its own defaults, whatever the settings screen saved ([#515](https://github.com/OpenReliant/openreliant/issues/515)) ([84e2c90](https://github.com/OpenReliant/openreliant/commit/84e2c909ed3f0de3ac3c7907993c7dafacbcb061))
* a manifest's models and sounds named with a folder are found on every system ([#778](https://github.com/OpenReliant/openreliant/issues/778)) ([ad197a1](https://github.com/OpenReliant/openreliant/commit/ad197a1a5e422c178ed21cb8135e4b72da3ce442)), closes [#768](https://github.com/OpenReliant/openreliant/issues/768)
* a mission that starts again at once no longer crashes ([#788](https://github.com/OpenReliant/openreliant/issues/788)) ([cb72007](https://github.com/OpenReliant/openreliant/commit/cb72007ab01090840a849bea3486d4597c4a7292)), closes [#785](https://github.com/OpenReliant/openreliant/issues/785)
* a mod's maps take their picture's mipmap levels, or are left out ([#777](https://github.com/OpenReliant/openreliant/issues/777)) ([1aeb9aa](https://github.com/OpenReliant/openreliant/commit/1aeb9aaf8c79ea18fb53a0f1769447a041f23979)), closes [#771](https://github.com/OpenReliant/openreliant/issues/771)
* a mod's piece of music loops back at the same moment as the game's ([#727](https://github.com/OpenReliant/openreliant/issues/727)) ([b512196](https://github.com/OpenReliant/openreliant/commit/b5121963c42bd01113d0d4f108d8576012030519)), closes [#726](https://github.com/OpenReliant/openreliant/issues/726)
* a mod's qualified names leave out its archive's .hog ([#700](https://github.com/OpenReliant/openreliant/issues/700)) ([737efcc](https://github.com/OpenReliant/openreliant/commit/737efcc6caed8c918db5c336848cb5ea83c3265a))
* a mod's record always gives its extra data ([#657](https://github.com/OpenReliant/openreliant/issues/657)) ([a1752cb](https://github.com/OpenReliant/openreliant/commit/a1752cb4d3e56aa051a52eb1657208882632d1d1))
* a mod's speech lines are found with .ut too ([#748](https://github.com/OpenReliant/openreliant/issues/748)) ([711b8c2](https://github.com/OpenReliant/openreliant/commit/711b8c2bb3db24f262f2e449ee1e16a0e86171af)), closes [#745](https://github.com/OpenReliant/openreliant/issues/745)
* a player script's self follows the player's ship from mission to mission ([#719](https://github.com/OpenReliant/openreliant/issues/719)) ([ddd6bd4](https://github.com/OpenReliant/openreliant/commit/ddd6bd4aceadddedf25c4affd793514696c07312)), closes [#718](https://github.com/OpenReliant/openreliant/issues/718)
* a point in front of the camera's plane no longer overflows the display's pixels ([#327](https://github.com/OpenReliant/openreliant/issues/327)) ([723cc58](https://github.com/OpenReliant/openreliant/commit/723cc5879480dd9cf844fa1be1a8fcba0a5fa3a3))
* a shot keeps its candidate parts by number ([#254](https://github.com/OpenReliant/openreliant/issues/254)) ([2568f14](https://github.com/OpenReliant/openreliant/commit/2568f14e5cf97c934aa2bd7a8d376afea9d08b0e)), closes [#253](https://github.com/OpenReliant/openreliant/issues/253)
* build OpenAL Soft optimized so HRTF keeps up with gunfire ([#173](https://github.com/OpenReliant/openreliant/issues/173)) ([03dd6c1](https://github.com/OpenReliant/openreliant/commit/03dd6c118964702b8e4187cf89c36910172581d8)), closes [#170](https://github.com/OpenReliant/openreliant/issues/170)
* capital ships turn flat, as the executable's flight stats have them ([#323](https://github.com/OpenReliant/openreliant/issues/323)) ([830c803](https://github.com/OpenReliant/openreliant/commit/830c803ec88b0e628ec9fa8923ac9c6c2b6b62a1))
* closing the ITAC no longer freezes the screen for seconds ([#575](https://github.com/OpenReliant/openreliant/issues/575)) ([8204f3b](https://github.com/OpenReliant/openreliant/commit/8204f3b84a7ec3a048d84a4aba2116a8732155d2)), closes [#565](https://github.com/OpenReliant/openreliant/issues/565)
* command_b pops its arguments and gives 1, as the game's stub does ([#460](https://github.com/OpenReliant/openreliant/issues/460)) ([a1a2fdd](https://github.com/OpenReliant/openreliant/commit/a1a2fdd7c3f95ad4c1ccc8eee4f046674ff57ce8)), closes [#428](https://github.com/OpenReliant/openreliant/issues/428)
* commit an object's next place where the game does ([#120](https://github.com/OpenReliant/openreliant/issues/120)) ([8cb1956](https://github.com/OpenReliant/openreliant/commit/8cb19560f303d2fcd8f4dbc452afb31b113c802f))
* every missile the loadout hangs is flown, whatever rack is left empty ([#452](https://github.com/OpenReliant/openreliant/issues/452)) ([3e6b9d9](https://github.com/OpenReliant/openreliant/commit/3e6b9d967f30162a9610015d235236f3263a6fb8)), closes [#451](https://github.com/OpenReliant/openreliant/issues/451)
* every part node hangs in its root's child list ([#228](https://github.com/OpenReliant/openreliant/issues/228)) ([0f0481c](https://github.com/OpenReliant/openreliant/commit/0f0481c5c9a07691c27bc71a1ba6e3ce7479a2b5))
* F2, F3 and F4 work in the sandbox alone ([#393](https://github.com/OpenReliant/openreliant/issues/393)) ([305f781](https://github.com/OpenReliant/openreliant/commit/305f7811f42ba1d9d18ddf4f30310c3fda7bda50))
* flush sltool output when a command fails ([#614](https://github.com/OpenReliant/openreliant/issues/614)) ([5cb1149](https://github.com/OpenReliant/openreliant/commit/5cb11490566bc8e73fb1e876fef0ec4c65735a49)), closes [#542](https://github.com/OpenReliant/openreliant/issues/542)
* game and mod files found as the original finds them, on every system ([#769](https://github.com/OpenReliant/openreliant/issues/769)) ([ebc9f9a](https://github.com/OpenReliant/openreliant/commit/ebc9f9a0b9d2198e8cdd54af60660d1708f48ea0))
* let the types say which memory OpenReliant writes and which formats it reads ([#772](https://github.com/OpenReliant/openreliant/issues/772)) ([3f3a09e](https://github.com/OpenReliant/openreliant/commit/3f3a09edf38a15f71d64de8c9d2f31d980cd6d99))
* log the errors OpenReliant used to drop silently ([#770](https://github.com/OpenReliant/openreliant/issues/770)) ([b9112c7](https://github.com/OpenReliant/openreliant/commit/b9112c7495635a8c5e8d20e15042d7aa3fd4a99f))
* missiles hurt the player's raised shields ([#243](https://github.com/OpenReliant/openreliant/issues/243)) ([86c1c9a](https://github.com/OpenReliant/openreliant/commit/86c1c9a65f44b00bfb720bae020e9581d28d5b46)), closes [#214](https://github.com/OpenReliant/openreliant/issues/214)
* mission 1's ambush ends, with the torpedoes flying and the players counted ([#367](https://github.com/OpenReliant/openreliant/issues/367)) ([a080117](https://github.com/OpenReliant/openreliant/commit/a080117506047cb936a1dda3eca8cc15188bc5cd))
* mods' guns based on the Nova Cannon, their flashes, and three smaller faults ([#737](https://github.com/OpenReliant/openreliant/issues/737)) ([f9516a3](https://github.com/OpenReliant/openreliant/commit/f9516a3fe32461686d40374a223e1c360edce67f))
* openreliant finds the game's folder by itself ([#671](https://github.com/OpenReliant/openreliant/issues/671)) ([f918762](https://github.com/OpenReliant/openreliant/commit/f918762946e1f5807898c5a964df83a8557b2651)), closes [#625](https://github.com/OpenReliant/openreliant/issues/625)
* openreliant joysticks says which settings it read ([#660](https://github.com/OpenReliant/openreliant/issues/660)) ([17a9491](https://github.com/OpenReliant/openreliant/commit/17a949140bf4eb8d58e36b2904ea413123ca156f)), closes [#411](https://github.com/OpenReliant/openreliant/issues/411)
* orthonormalize each object's orientation in turn, as the game does ([#123](https://github.com/OpenReliant/openreliant/issues/123)) ([c73d117](https://github.com/OpenReliant/openreliant/commit/c73d1172ed04467ba15d7f05dc1d3235b62a02f7))
* scale damage by the difficulty setting ([#178](https://github.com/OpenReliant/openreliant/issues/178)) ([c1f2fd1](https://github.com/OpenReliant/openreliant/commit/c1f2fd16fd9d92a689b04365c21e65f722176ecd)), closes [#176](https://github.com/OpenReliant/openreliant/issues/176)
* screenshots load only the mods that are on ([#713](https://github.com/OpenReliant/openreliant/issues/713)) ([ba85083](https://github.com/OpenReliant/openreliant/commit/ba8508367c09a172ff6c83d5222d3bdeb8d1a644)), closes [#710](https://github.com/OpenReliant/openreliant/issues/710)
* ships launch out of the hangar bays of the Bremen and the other carriers ([#584](https://github.com/OpenReliant/openreliant/issues/584)) ([b66f28f](https://github.com/OpenReliant/openreliant/commit/b66f28f2059170d236fe7a61b2a3be2819025922)), closes [#579](https://github.com/OpenReliant/openreliant/issues/579)
* ships with retro thrusters can use reverse thrust ([#658](https://github.com/OpenReliant/openreliant/issues/658)) ([7a69824](https://github.com/OpenReliant/openreliant/commit/7a69824fe0e269e15ce97592c28ddd77c0926c05)), closes [#655](https://github.com/OpenReliant/openreliant/issues/655)
* SHP models end at the terminator's tag, as the original reads them ([#511](https://github.com/OpenReliant/openreliant/issues/511)) ([dbd747a](https://github.com/OpenReliant/openreliant/commit/dbd747a84e577b6c03e01b52e902a5abaa6d5d95))
* speech in the rooms, the induction and the briefing lasts its length without sound ([#750](https://github.com/OpenReliant/openreliant/issues/750)) ([78b3541](https://github.com/OpenReliant/openreliant/commit/78b3541ee079e20798c826f163d77cda2b36e353)), closes [#739](https://github.com/OpenReliant/openreliant/issues/739)
* start the sandbox's Sabres 150000 off ([#161](https://github.com/OpenReliant/openreliant/issues/161)) ([10517ea](https://github.com/OpenReliant/openreliant/commit/10517ea526e1b33e02b2a989b667f16810d00944))
* start the sandbox's Sabres further off ([#160](https://github.com/OpenReliant/openreliant/issues/160)) ([bfce022](https://github.com/OpenReliant/openreliant/commit/bfce0222f299efe2a295618c24bdf068d59779ff))
* the 45th's wingmen fly under their own names, which change as they die ([#596](https://github.com/OpenReliant/openreliant/issues/596)) ([420fd20](https://github.com/OpenReliant/openreliant/commit/420fd2029f3689321e70faeb2a20217631138c30)), closes [#564](https://github.com/OpenReliant/openreliant/issues/564)
* the bananas example's script runs again ([#687](https://github.com/OpenReliant/openreliant/issues/687)) ([4d300cd](https://github.com/OpenReliant/openreliant/commit/4d300cd8621f2e31a5cd578319657c53eb272103))
* the cockpit's shadows are dark enough to see ([#659](https://github.com/OpenReliant/openreliant/issues/659)) ([d477cc2](https://github.com/OpenReliant/openreliant/commit/d477cc2bdd660dbbbe731dcc91f99d0154ecd502)), closes [#644](https://github.com/OpenReliant/openreliant/issues/644)
* the display marks the player's nav point, and keeps its message lines ([#654](https://github.com/OpenReliant/openreliant/issues/654)) ([18f68c0](https://github.com/OpenReliant/openreliant/commit/18f68c0d78524e721d04a30014001f30a355239c)), closes [#643](https://github.com/OpenReliant/openreliant/issues/643) [#653](https://github.com/OpenReliant/openreliant/issues/653)
* the draw budget stays raised in the loadout and under --original ([#712](https://github.com/OpenReliant/openreliant/issues/712)) ([8ed093b](https://github.com/OpenReliant/openreliant/commit/8ed093bfd063bf8a33a804c77dcdc6bd922de7d6)), closes [#709](https://github.com/OpenReliant/openreliant/issues/709)
* the game's text stands on its dark edge, and the display writes in Newtown ([#552](https://github.com/OpenReliant/openreliant/issues/552)) ([5871df8](https://github.com/OpenReliant/openreliant/commit/5871df8640d53f4e22a93ac06201601f90ab3bc3))
* the GPU's pipelines made as the game starts, so a new effect doesn't stall a fight ([#434](https://github.com/OpenReliant/openreliant/issues/434)) ([448fa8f](https://github.com/OpenReliant/openreliant/commit/448fa8fd042aaabf9516c0441a370a282d43f8c7)), closes [#430](https://github.com/OpenReliant/openreliant/issues/430)
* the hangar's beacons flash on the launching ship's hull ([#347](https://github.com/OpenReliant/openreliant/issues/347)) ([93ed976](https://github.com/OpenReliant/openreliant/commit/93ed97682027dd4e3ce8f606e8c092494006ca35))
* the menu music fades out as a new game's intro starts ([#571](https://github.com/OpenReliant/openreliant/issues/571)) ([b1c8eba](https://github.com/OpenReliant/openreliant/commit/b1c8ebab66cf860ac9af63b23db44eba86fe1622)), closes [#561](https://github.com/OpenReliant/openreliant/issues/561)
* the menus' and the display's images keep clean edges ([#445](https://github.com/OpenReliant/openreliant/issues/445)) ([9c69f05](https://github.com/OpenReliant/openreliant/commit/9c69f052c5a77e04a59c0190761340301073f924)), closes [#443](https://github.com/OpenReliant/openreliant/issues/443)
* the menus' text keeps its fonts' own pixels and greys, without stray pixels ([#444](https://github.com/OpenReliant/openreliant/issues/444)) ([a046876](https://github.com/OpenReliant/openreliant/commit/a0468763c03613edf14e163fc2b4c42f184145f8)), closes [#427](https://github.com/OpenReliant/openreliant/issues/427)
* the pause menu opens for the window's focus only with a mission loaded ([#455](https://github.com/OpenReliant/openreliant/issues/455)) ([7d7b21e](https://github.com/OpenReliant/openreliant/commit/7d7b21ece6b84018f61d73374e15f794d155a873)), closes [#454](https://github.com/OpenReliant/openreliant/issues/454)
* the player's engine is heard after any launch, and any carrier launches ships ([#759](https://github.com/OpenReliant/openreliant/issues/759)) ([7a78cf0](https://github.com/OpenReliant/openreliant/commit/7a78cf03f52302c2ccbba4a4e2300894f8a21c5c)), closes [#746](https://github.com/OpenReliant/openreliant/issues/746)
* the player's schematic keeps its place while shaken. ([00fa29b](https://github.com/OpenReliant/openreliant/commit/00fa29b4604d5f87fad7d91f0ec0d6519f44beed))
* the player's subtarget is picked out in red on its target's model ([#708](https://github.com/OpenReliant/openreliant/issues/708)) ([bfad3e2](https://github.com/OpenReliant/openreliant/commit/bfad3e22aa504d5e3c0cec085369d309e1f7a2e6)), closes [#531](https://github.com/OpenReliant/openreliant/issues/531) [#686](https://github.com/OpenReliant/openreliant/issues/686)
* the player's target is dropped once it is out of reach ([#707](https://github.com/OpenReliant/openreliant/issues/707)) ([19c6665](https://github.com/OpenReliant/openreliant/commit/19c6665889622d8543c597786d617de7190ea7f3)), closes [#696](https://github.com/OpenReliant/openreliant/issues/696)
* the pointer is cut at the screen's edges, as the game's screen cut it ([#656](https://github.com/OpenReliant/openreliant/issues/656)) ([4a0ada8](https://github.com/OpenReliant/openreliant/commit/4a0ada8e31e608a52c8e192330618485e599b3ef)), closes [#645](https://github.com/OpenReliant/openreliant/issues/645)
* the radio's lines last their length without sound, so their faces show ([#741](https://github.com/OpenReliant/openreliant/issues/741)) ([3539004](https://github.com/OpenReliant/openreliant/commit/3539004da2ddf444032aa504dd4bd9c5c04f89da)), closes [#740](https://github.com/OpenReliant/openreliant/issues/740)
* the releases carry sltool, with its own version ([#549](https://github.com/OpenReliant/openreliant/issues/549)) ([a7c9efc](https://github.com/OpenReliant/openreliant/commit/a7c9efcca132773e52006d29ce0f073c0379e8f1))
* the sandbox's capital ships hold their fire until the wing is out ([#336](https://github.com/OpenReliant/openreliant/issues/336)) ([8baa2d2](https://github.com/OpenReliant/openreliant/commit/8baa2d2df3b8a955012139033791aaa90558e87b))
* the small target display names the target's pilot ([#573](https://github.com/OpenReliant/openreliant/issues/573)) ([b6613d9](https://github.com/OpenReliant/openreliant/commit/b6613d900fb90be36f59ba32a1bbca98c3b1f9a3)), closes [#564](https://github.com/OpenReliant/openreliant/issues/564) [#529](https://github.com/OpenReliant/openreliant/issues/529)
* the source map keeps dmscenarios.cpp and places airipper.cpp's code to its end ([#774](https://github.com/OpenReliant/openreliant/issues/774)) ([5cebecb](https://github.com/OpenReliant/openreliant/commit/5cebecb2d30bf460ca3b1ac4af22b78cec3b76c6))
* the steady lights no longer turn the launch bay all red ([#569](https://github.com/OpenReliant/openreliant/issues/569)) ([4982462](https://github.com/OpenReliant/openreliant/commit/4982462b85b147c6de6cf4a5483d65ece7008028)), closes [#567](https://github.com/OpenReliant/openreliant/issues/567)
* the Storks drop their satellites, which open out their panels ([#586](https://github.com/OpenReliant/openreliant/issues/586)) ([24acc49](https://github.com/OpenReliant/openreliant/commit/24acc499f05e52a96a434d6c4abc9799afdd6ea5)), closes [#580](https://github.com/OpenReliant/openreliant/issues/580)
* the target camera goes round the player's target ([#652](https://github.com/OpenReliant/openreliant/issues/652)) ([537ecb2](https://github.com/OpenReliant/openreliant/commit/537ecb2ea908f0bcde7b73b3bca60bfe35f7678d)), closes [#639](https://github.com/OpenReliant/openreliant/issues/639)
* the Zakov's fighters wait on its launch points and launch from them ([#576](https://github.com/OpenReliant/openreliant/issues/576)) ([db73e7d](https://github.com/OpenReliant/openreliant/commit/db73e7d0680b2923005cb2afc40161d1548e45fd))
* type the docking step word as the station's or the limpet car's ([#773](https://github.com/OpenReliant/openreliant/issues/773)) ([0c1e9d2](https://github.com/OpenReliant/openreliant/commit/0c1e9d2eb23011d1751707c23521164f324509f2))


### Performance

* a model's mod pictures load together, and PNGs inflate with zlib ([#694](https://github.com/OpenReliant/openreliant/issues/694)) ([f12c4d8](https://github.com/OpenReliant/openreliant/commit/f12c4d8bab3fa0fb7c22639ebbd621745f7ca1de)), closes [#692](https://github.com/OpenReliant/openreliant/issues/692)
* mods' pictures are mipmapped on every core ([#693](https://github.com/OpenReliant/openreliant/issues/693)) ([fc786a8](https://github.com/OpenReliant/openreliant/commit/fc786a85e09d9444d72b824cdb1ff639e6ebdcaf))


### Documentation

* a complete pass over the modding and scripting guides ([#685](https://github.com/OpenReliant/openreliant/issues/685)) ([f8854a6](https://github.com/OpenReliant/openreliant/commit/f8854a6ced8bff5a1ddaacc9ceb8309dbeba5f3d))
* a contributing guide for people and coding agents ([#252](https://github.com/OpenReliant/openreliant/issues/252)) ([0cbd044](https://github.com/OpenReliant/openreliant/commit/0cbd0443b25341e3e59754d9424593fe2f9593fc)), closes [#249](https://github.com/OpenReliant/openreliant/issues/249)
* a Mammoth's cargo slots are hidden by the mission's script ([#374](https://github.com/OpenReliant/openreliant/issues/374)) ([a7efcad](https://github.com/OpenReliant/openreliant/commit/a7efcade8f3643e840773ef624cd43c8f35bfbe6)), closes [#324](https://github.com/OpenReliant/openreliant/issues/324)
* a page on the website on how to contribute ([#706](https://github.com/OpenReliant/openreliant/issues/706)) ([9ec498a](https://github.com/OpenReliant/openreliant/commit/9ec498a48e711eae0ed474aa1e93b6421b388a33))
* a shorter README status, with the graphics and rumble ([#394](https://github.com/OpenReliant/openreliant/issues/394)) ([a9c5185](https://github.com/OpenReliant/openreliant/commit/a9c5185e14d8962724888b64a388ab10705d9d7b))
* a website with the latest downloads, what OpenReliant is, the roadmap and the mods ([#702](https://github.com/OpenReliant/openreliant/issues/702)) ([017ce33](https://github.com/OpenReliant/openreliant/commit/017ce33edfbca6ba4f5a90e776ef9fb2d9d9e8c0))
* describe OpenReliant as a faithful reimplementation on SDL3 and Vulkan ([#108](https://github.com/OpenReliant/openreliant/issues/108)) ([d451d23](https://github.com/OpenReliant/openreliant/commit/d451d238b0d3fd14e808f12132c9a6a3aa098f41))
* describe the flying sandbox and the release builds in the README ([a033728](https://github.com/OpenReliant/openreliant/commit/a033728ab9349116056454a5f7e0a34dac082f90))
* Enriquez is a woman in the docs and comments ([#572](https://github.com/OpenReliant/openreliant/issues/572)) ([24e6eac](https://github.com/OpenReliant/openreliant/commit/24e6eacb8ff733279d89db8279d23251d0012168))
* importing mods is dropped from the mod manager's plan ([#599](https://github.com/OpenReliant/openreliant/issues/599)) ([f654794](https://github.com/OpenReliant/openreliant/commit/f654794a9b453f80f494d5f805f726f0da483bb2))
* one copy of the options, the keys, the settings and the guide's index ([#487](https://github.com/OpenReliant/openreliant/issues/487)) ([3359402](https://github.com/OpenReliant/openreliant/commit/335940266e18bfc92faa7883c9232fd0603e8b53))
* plain wording in the briefing, the induction and the sound timer's comments ([#578](https://github.com/OpenReliant/openreliant/issues/578)) ([0627645](https://github.com/OpenReliant/openreliant/commit/0627645cacf53e7d83a0a163d2162375c8d0cab3))
* point the gaps the closed issues left at the open ones ([#389](https://github.com/OpenReliant/openreliant/issues/389)) ([0c940ef](https://github.com/OpenReliant/openreliant/commit/0c940ef6294573185ea031e32f769c160793afea))
* refresh the notes that said ported work wasn't, and links to closed issues ([#723](https://github.com/OpenReliant/openreliant/issues/723)) ([be75223](https://github.com/OpenReliant/openreliant/commit/be75223856e1ea6567549c769bebe62c230ff5cc)), closes [#208](https://github.com/OpenReliant/openreliant/issues/208)
* rewrite the README status and download instructions in plain language ([6f76d3c](https://github.com/OpenReliant/openreliant/commit/6f76d3ccffd3c59ad90aef7d3208145cd3ba396b))
* say the sandbox is what OpenReliant runs as for now ([ea24b1a](https://github.com/OpenReliant/openreliant/commit/ea24b1a229d94e3daa8d2ac74277b199fc647e05))
* separate user guide and rewrite documentation with concise, natural phrasing ([#229](https://github.com/OpenReliant/openreliant/issues/229)) ([ed481db](https://github.com/OpenReliant/openreliant/commit/ed481dbab7cab794b7738475fb3fe511c3ce0260))
* the documentation on the website, at /docs/, in its style ([#704](https://github.com/OpenReliant/openreliant/issues/704)) ([28bda50](https://github.com/OpenReliant/openreliant/commit/28bda5024f30ed29c2045e4918b7217be4a39840))
* the modding and scripting guides, complete for new and experienced modders ([#747](https://github.com/OpenReliant/openreliant/issues/747)) ([5a640c2](https://github.com/OpenReliant/openreliant/commit/5a640c2d97625ad39d9ffbf76ee8ae5af40adc5f)), closes [#744](https://github.com/OpenReliant/openreliant/issues/744)
* the README's status is mission 1 played through, and how to start it ([#392](https://github.com/OpenReliant/openreliant/issues/392)) ([9726c5e](https://github.com/OpenReliant/openreliant/commit/9726c5e35cacbb125155bdf3ec643d7a4025e927))
* the software device draws the display's text ([#129](https://github.com/OpenReliant/openreliant/issues/129)) ([a45c43c](https://github.com/OpenReliant/openreliant/commit/a45c43cc837d79cfb2cc737009f851626e327248))
* the website in the game's menu font, with the story of its war ([#715](https://github.com/OpenReliant/openreliant/issues/715)) ([4150676](https://github.com/OpenReliant/openreliant/commit/4150676e798176f3bbcc7c9872c52c20a333f296))
* the website points to building from source for a sneak peek ([#705](https://github.com/OpenReliant/openreliant/issues/705)) ([f6ec789](https://github.com/OpenReliant/openreliant/commit/f6ec7892af6f07cd6417d34ff8947080fd4e2fa0))
* the website speaks to players ([#703](https://github.com/OpenReliant/openreliant/issues/703)) ([242e4eb](https://github.com/OpenReliant/openreliant/commit/242e4ebeaf87276c4f121792e5f1638ff7883d4f))
* the website's roadmap shows the beta and the 1.0 release ([#755](https://github.com/OpenReliant/openreliant/issues/755)) ([d1b6b85](https://github.com/OpenReliant/openreliant/commit/d1b6b85f6ece34437655f65a9f87931f358da5bd))
* what keeps the hit's red away ([#272](https://github.com/OpenReliant/openreliant/issues/272)) ([f36690c](https://github.com/OpenReliant/openreliant/commit/f36690c3a52b8194e8bafd1f826b884de92edb59))

## [0.6.2](https://github.com/OpenReliant/openreliant/compare/v0.6.1...v0.6.2) (2026-10-02)


### Fixes

* the game's text stands on its dark edge, and the display writes in Newtown ([#552](https://github.com/OpenReliant/openreliant/issues/552)) ([5871df8](https://github.com/OpenReliant/openreliant/commit/5871df8640d53f4e22a93ac06201601f90ab3bc3))

## [0.6.1](https://github.com/vdmkenny/openreliant/compare/v0.6.0...v0.6.1) (2026-10-02)


### Fixes

* the releases carry sltool, with its own version ([#549](https://github.com/vdmkenny/openreliant/issues/549)) ([a7c9efc](https://github.com/vdmkenny/openreliant/commit/a7c9efcca132773e52006d29ce0f073c0379e8f1))

## [0.6.0](https://github.com/vdmkenny/openreliant/compare/v0.5.0...v0.6.0) (2026-10-02)


### Features

* a subtle room between missions, and Enriquez's last word as loud as the narration ([#432](https://github.com/vdmkenny/openreliant/issues/432)) ([2a8b22b](https://github.com/vdmkenny/openreliant/commit/2a8b22b0373dcc2da41936f0bafb00e3cca39013)), closes [#425](https://github.com/vdmkenny/openreliant/issues/425) [#431](https://github.com/vdmkenny/openreliant/issues/431)
* crisper menu text, drawn from the glyphs' coverage ([#424](https://github.com/vdmkenny/openreliant/issues/424)) ([0e2bc13](https://github.com/vdmkenny/openreliant/commit/0e2bc13db1db638764b29d9aaf6b8729e588f3fd)), closes [#410](https://github.com/vdmkenny/openreliant/issues/410)
* four more of the scripts' commands, and three more orders ([#482](https://github.com/vdmkenny/openreliant/issues/482)) ([bb75b81](https://github.com/vdmkenny/openreliant/commit/bb75b814cf7afa321ebf6501627a12da17b2798b))
* Instant Action, with the gates, the countdown and its bosses' commands ([#408](https://github.com/vdmkenny/openreliant/issues/408)) ([7f3525a](https://github.com/vdmkenny/openreliant/commit/7f3525a11f969b69bdeb04ea8bdb0bbaff603665)), closes [#399](https://github.com/vdmkenny/openreliant/issues/399) [#382](https://github.com/vdmkenny/openreliant/issues/382)
* interface pictures from mods at any size, and widescreen backgrounds ([#510](https://github.com/vdmkenny/openreliant/issues/510)) ([547aee6](https://github.com/vdmkenny/openreliant/commit/547aee62ab8b33e88ac02579a0e5cf391c7ab4b3))
* materials reflect the sky and the nebula around the ship ([#506](https://github.com/vdmkenny/openreliant/issues/506)) ([cb8301f](https://github.com/vdmkenny/openreliant/commit/cb8301ffb4723835332f76a544507001f3769263))
* mods in the game's mods folder replace and add to its files ([#500](https://github.com/vdmkenny/openreliant/issues/500)) ([73f36c9](https://github.com/vdmkenny/openreliant/commit/73f36c94275c6550e639b0f594ee17e2e66271e5))
* normal maps shade the ambient light, with specular anti-aliasing ([#548](https://github.com/vdmkenny/openreliant/issues/548)) ([6f2341e](https://github.com/vdmkenny/openreliant/commit/6f2341e2243851a9e9c6124763eaa78c88535b44))
* OpenReliant's options kept in starlancer.ini ([#485](https://github.com/vdmkenny/openreliant/issues/485)) ([2c0d255](https://github.com/vdmkenny/openreliant/commit/2c0d255b1f9b63cdb142b96b475f0f553e41606c))
* physically based materials from mods' normal and material maps ([#505](https://github.com/vdmkenny/openreliant/issues/505)) ([e9910c2](https://github.com/vdmkenny/openreliant/commit/e9910c2a04f6909275bd8cffd08246b89b4de403))
* saving and loading the campaign, in the original's saved games ([#476](https://github.com/vdmkenny/openreliant/issues/476)) ([4edd6e4](https://github.com/vdmkenny/openreliant/commit/4edd6e42b32a2bdc76f1a03dd5eb06468e73c9ac))
* sltool hog pack, with a RefPack encoder that keeps to the game's in-place expansion ([#429](https://github.com/vdmkenny/openreliant/issues/429)) ([d2553e5](https://github.com/vdmkenny/openreliant/commit/d2553e5bfaed5a2e068a6fb52567a54e7ff1fbc4))
* textures from mods as PNG pictures at any size ([#504](https://github.com/vdmkenny/openreliant/issues/504)) ([cad93f8](https://github.com/vdmkenny/openreliant/commit/cad93f8c0156cae13c7f9c757d2bbee7b7a48c0d))
* the 0 key saves a screenshot in flight, and O in the briefing, as PNG files ([#438](https://github.com/vdmkenny/openreliant/issues/438)) ([00a1489](https://github.com/vdmkenny/openreliant/commit/00a14897621319afcef7cd68d1eb3274c59450b5))
* the briefing, from the briefing room's door to Enriquez's last word ([#426](https://github.com/vdmkenny/openreliant/issues/426)) ([bdebf75](https://github.com/vdmkenny/openreliant/commit/bdebf755f1e368ae64ac83e064d0f4e7c1b750e3))
* the campaign goes on after a mission, and a lost one turns to the restart screen ([#458](https://github.com/vdmkenny/openreliant/issues/458)) ([b3b3fd6](https://github.com/vdmkenny/openreliant/commit/b3b3fd631620daedd7977cf2814269f01bc66e3a)), closes [#440](https://github.com/vdmkenny/openreliant/issues/440)
* the CD player, with each carrier's list of the game's music ([#516](https://github.com/vdmkenny/openreliant/issues/516)) ([1e6783a](https://github.com/vdmkenny/openreliant/commit/1e6783acd06c02107617286cbcedb84a01d14760)), closes [#422](https://github.com/vdmkenny/openreliant/issues/422)
* the crew in the rooms, with their lines ([#519](https://github.com/vdmkenny/openreliant/issues/519)) ([cd7487f](https://github.com/vdmkenny/openreliant/commit/cd7487f06c7ee7671c4c82a4a5a2102517b28c8f)), closes [#418](https://github.com/vdmkenny/openreliant/issues/418)
* the default bindings from DEFAULT.TXT, as the original reads them ([#522](https://github.com/vdmkenny/openreliant/issues/522)) ([a1cdcaa](https://github.com/vdmkenny/openreliant/commit/a1cdcaa6a1c76d8c22f85e30e878a3e946de3539)), closes [#488](https://github.com/vdmkenny/openreliant/issues/488)
* the game opens in the front end's main menu ([#405](https://github.com/vdmkenny/openreliant/issues/405)) ([bc2625f](https://github.com/vdmkenny/openreliant/commit/bc2625f8aa62e0a92bd35f9d37b7e49128f7a72c))
* the graphics on the VIDEO tab, ORIGINAL or MODERN, with their options in a list ([#525](https://github.com/vdmkenny/openreliant/issues/525)) ([2672ace](https://github.com/vdmkenny/openreliant/commit/2672acebfd7d24409831355b64100f2b46bfe2ff))
* the hangar, landing and chapter movies, from the discs' archives ([#417](https://github.com/vdmkenny/openreliant/issues/417)) ([414f1c0](https://github.com/vdmkenny/openreliant/commit/414f1c025699aa0631bd05d0aadbf3539f8c1d67))
* the interface's text in outline fonts, drawn at the window's resolution ([#521](https://github.com/vdmkenny/openreliant/issues/521)) ([32c7cea](https://github.com/vdmkenny/openreliant/commit/32c7cea35617770110485810f8a8fa7c07fa957a)), closes [#508](https://github.com/vdmkenny/openreliant/issues/508)
* the ITAC, with the debriefing after each mission of the campaign ([#469](https://github.com/vdmkenny/openreliant/issues/469)) ([1bd3ad4](https://github.com/vdmkenny/openreliant/commit/1bd3ad44dd68454263b2702b7a42a9ee737ef61b))
* the keys named as the keyboard's layout names them ([#523](https://github.com/vdmkenny/openreliant/issues/523)) ([67cd20a](https://github.com/vdmkenny/openreliant/commit/67cd20a6697d47a6cc1174327b93f2f8ca24fe8f)), closes [#489](https://github.com/vdmkenny/openreliant/issues/489)
* the last commands missions 4 and 5 run, and steady lights that shine as real lights ([#543](https://github.com/vdmkenny/openreliant/issues/543)) ([3b996f9](https://github.com/vdmkenny/openreliant/commit/3b996f92134ccc3b8aa40fbfa684271368a803d3))
* the loading screens as the game starts and before each mission ([#409](https://github.com/vdmkenny/openreliant/issues/409)) ([617a1df](https://github.com/vdmkenny/openreliant/commit/617a1df11755057354e03776e30380184f7d1ef7)), closes [#402](https://github.com/vdmkenny/openreliant/issues/402)
* the loadout offers the ships the pilot has earned, and the mission is flown in the one chosen ([#449](https://github.com/vdmkenny/openreliant/issues/449)) ([0d84409](https://github.com/vdmkenny/openreliant/commit/0d844098c2f0be6d012f3c64371cf15118f58507))
* the loadout's internal guns view, the ship turning into its guns as a glowing plane sweeps across it ([#456](https://github.com/vdmkenny/openreliant/issues/456)) ([7b95d4e](https://github.com/vdmkenny/openreliant/commit/7b95d4e48dd08975927f088bceee0a7281e6cfa9)), closes [#448](https://github.com/vdmkenny/openreliant/issues/448) [#44](https://github.com/vdmkenny/openreliant/issues/44)
* the loadout's missile page hangs missiles on the ship, and the mission is flown with them ([#450](https://github.com/vdmkenny/openreliant/issues/450)) ([30bffa7](https://github.com/vdmkenny/openreliant/commit/30bffa70137569a9de4bdab7d6d0e0e17a00eeb8)), closes [#447](https://github.com/vdmkenny/openreliant/issues/447)
* the locker, with the pilot's medals and ribbons ([#517](https://github.com/vdmkenny/openreliant/issues/517)) ([fdbfc0c](https://github.com/vdmkenny/openreliant/commit/fdbfc0ce5c1a32f093ebf7e5d6d18637de12868f)), closes [#421](https://github.com/vdmkenny/openreliant/issues/421)
* the movies, played by FFmpeg's Bink decoders ([#415](https://github.com/vdmkenny/openreliant/issues/415)) ([a0ff175](https://github.com/vdmkenny/openreliant/commit/a0ff175ea7edd648985bca64198db61b01d7fb54))
* the original's texture detail, graphic detail and light maps, in the VIDEO tab's list ([#527](https://github.com/vdmkenny/openreliant/issues/527)) ([6fe8933](https://github.com/vdmkenny/openreliant/commit/6fe89333fb24ee11200264769429b75fce0c4fce))
* the pilot roster, with its call signs and SET GAME DIFFICULTY ([#413](https://github.com/vdmkenny/openreliant/issues/413)) ([feed66d](https://github.com/vdmkenny/openreliant/commit/feed66d7706bcec2e345aa72e6755d3fb778dc9b)), closes [#397](https://github.com/vdmkenny/openreliant/issues/397)
* the Reliant's rooms, with a new pilot's induction, the news and the in-game options ([#423](https://github.com/vdmkenny/openreliant/issues/423)) ([c5d958e](https://github.com/vdmkenny/openreliant/commit/c5d958eef6cb6289e25daa5b4b0ff3fbec2c7634)), closes [#398](https://github.com/vdmkenny/openreliant/issues/398)
* the Scanner and Fire commands ([#534](https://github.com/vdmkenny/openreliant/issues/534)) ([22dc480](https://github.com/vdmkenny/openreliant/commit/22dc480ded3b641f098788f4e0989119bcdc11ac))
* the settings screen with its controls, from GAME OPTIONS, the in-game options, the pause menu and F1 ([#490](https://github.com/vdmkenny/openreliant/issues/490)) ([eb37e7a](https://github.com/vdmkenny/openreliant/commit/eb37e7a6e9332876063fffcb3c859c5836016b45))
* the settings screen's AUDIO tab, with OpenReliant's sound options ([#492](https://github.com/vdmkenny/openreliant/issues/492)) ([280db05](https://github.com/vdmkenny/openreliant/commit/280db056e7c5ac333b7e70768b009a69e511cf2b))
* the settings screen's VIDEO and GRAPHICS tabs, and the brightness ([#494](https://github.com/vdmkenny/openreliant/issues/494)) ([898b73c](https://github.com/vdmkenny/openreliant/commit/898b73c45051e09bf9c07812e569c4f31f8768e2))
* the simulator pod, with its training missions and Instant Action ([#513](https://github.com/vdmkenny/openreliant/issues/513)) ([ebbffff](https://github.com/vdmkenny/openreliant/commit/ebbfffff2e139f7317650e5b29f48f7ee49969b4))
* the system's pointer hides in full screen, and once it rests over the window ([#439](https://github.com/vdmkenny/openreliant/issues/439)) ([1bf742e](https://github.com/vdmkenny/openreliant/commit/1bf742ede4b6ce2ca0b7740dabaa1eff752b15eb)), closes [#433](https://github.com/vdmkenny/openreliant/issues/433)
* write SHP models, and check that each comes back the same ([#474](https://github.com/vdmkenny/openreliant/issues/474)) ([fd480a8](https://github.com/vdmkenny/openreliant/commit/fd480a8510c02be5809f09f0dca1431dd3ef3ebc))


### Fixes

* a front end screen is entered before its first frame is drawn, without a flash ([#457](https://github.com/vdmkenny/openreliant/issues/457)) ([ca4f1b7](https://github.com/vdmkenny/openreliant/commit/ca4f1b7bb1bb00af9a7603dc2bf5091a864d56ec)), closes [#453](https://github.com/vdmkenny/openreliant/issues/453)
* a gamepad works with its own defaults, whatever the settings screen saved ([#515](https://github.com/vdmkenny/openreliant/issues/515)) ([84e2c90](https://github.com/vdmkenny/openreliant/commit/84e2c909ed3f0de3ac3c7907993c7dafacbcb061))
* command_b pops its arguments and gives 1, as the game's stub does ([#460](https://github.com/vdmkenny/openreliant/issues/460)) ([a1a2fdd](https://github.com/vdmkenny/openreliant/commit/a1a2fdd7c3f95ad4c1ccc8eee4f046674ff57ce8)), closes [#428](https://github.com/vdmkenny/openreliant/issues/428)
* every missile the loadout hangs is flown, whatever rack is left empty ([#452](https://github.com/vdmkenny/openreliant/issues/452)) ([3e6b9d9](https://github.com/vdmkenny/openreliant/commit/3e6b9d967f30162a9610015d235236f3263a6fb8)), closes [#451](https://github.com/vdmkenny/openreliant/issues/451)
* SHP models end at the terminator's tag, as the original reads them ([#511](https://github.com/vdmkenny/openreliant/issues/511)) ([dbd747a](https://github.com/vdmkenny/openreliant/commit/dbd747a84e577b6c03e01b52e902a5abaa6d5d95))
* the GPU's pipelines made as the game starts, so a new effect doesn't stall a fight ([#434](https://github.com/vdmkenny/openreliant/issues/434)) ([448fa8f](https://github.com/vdmkenny/openreliant/commit/448fa8fd042aaabf9516c0441a370a282d43f8c7)), closes [#430](https://github.com/vdmkenny/openreliant/issues/430)
* the menus' and the display's images keep clean edges ([#445](https://github.com/vdmkenny/openreliant/issues/445)) ([9c69f05](https://github.com/vdmkenny/openreliant/commit/9c69f052c5a77e04a59c0190761340301073f924)), closes [#443](https://github.com/vdmkenny/openreliant/issues/443)
* the menus' text keeps its fonts' own pixels and greys, without stray pixels ([#444](https://github.com/vdmkenny/openreliant/issues/444)) ([a046876](https://github.com/vdmkenny/openreliant/commit/a0468763c03613edf14e163fc2b4c42f184145f8)), closes [#427](https://github.com/vdmkenny/openreliant/issues/427)
* the pause menu opens for the window's focus only with a mission loaded ([#455](https://github.com/vdmkenny/openreliant/issues/455)) ([7d7b21e](https://github.com/vdmkenny/openreliant/commit/7d7b21ece6b84018f61d73374e15f794d155a873)), closes [#454](https://github.com/vdmkenny/openreliant/issues/454)


### Documentation

* one copy of the options, the keys, the settings and the guide's index ([#487](https://github.com/vdmkenny/openreliant/issues/487)) ([3359402](https://github.com/vdmkenny/openreliant/commit/335940266e18bfc92faa7883c9232fd0603e8b53))

## [0.5.1](https://github.com/vdmkenny/openreliant/compare/v0.5.0...v0.5.1) (2026-09-29)


### Fixes

* the GPU's pipelines made as the game starts, so a new effect doesn't stall a fight ([#434](https://github.com/vdmkenny/openreliant/issues/434)) ([f511a17](https://github.com/vdmkenny/openreliant/commit/f511a1704d613dd16d5f4eee36b2deffcb19f03d)), closes [#430](https://github.com/vdmkenny/openreliant/issues/430)

## [0.5.0](https://github.com/vdmkenny/openreliant/compare/v0.4.0...v0.5.0) (2026-09-27)


### Features

* a mission's end pauses into the menu ([#369](https://github.com/vdmkenny/openreliant/issues/369)) ([e79fc12](https://github.com/vdmkenny/openreliant/commit/e79fc121755bfa1291802e46090219d0a3cfd3d0)), closes [#368](https://github.com/vdmkenny/openreliant/issues/368)
* Find New Target, Escort and Mill ([#315](https://github.com/vdmkenny/openreliant/issues/315)) ([ab6a94b](https://github.com/vdmkenny/openreliant/commit/ab6a94b01f4ec1ef8282289ac8708a268528ce78))
* hitting friends draws Moose's warnings, and destroying one sends the player home ([#385](https://github.com/vdmkenny/openreliant/issues/385)) ([6df33a1](https://github.com/vdmkenny/openreliant/commit/6df33a1fe211f813d3156d2501d9415f241a8290))
* joysticks --watch shows every axis and button by its number, in place ([#299](https://github.com/vdmkenny/openreliant/issues/299)) ([53e34b6](https://github.com/vdmkenny/openreliant/commit/53e34b6f3256082937034541821c9085fd6a2e24))
* mission 1's convoy commands, PRIMARY TARGET and the nav pointer ([#313](https://github.com/vdmkenny/openreliant/issues/313)) ([1d42b08](https://github.com/vdmkenny/openreliant/commit/1d42b08bfc0c45ece4b8168b3bf29632a4539c5d))
* missions load and bind as a mission's start does ([#284](https://github.com/vdmkenny/openreliant/issues/284)) ([ee4a103](https://github.com/vdmkenny/openreliant/commit/ee4a1038a0091025c6947005523821f3a6f6d58e))
* Object Attach and Toggle Cloak ([#316](https://github.com/vdmkenny/openreliant/issues/316)) ([4c6fb2e](https://github.com/vdmkenny/openreliant/commit/4c6fb2ecf1a0c84604b617b770c6a06320af4c4c))
* PERMISSION TO LAND is asked and answered on the radio ([#377](https://github.com/vdmkenny/openreliant/issues/377)) ([ead1615](https://github.com/vdmkenny/openreliant/commit/ead16152daca16dd7986abb0d587877216ff7811))
* planets are set up as the original sets them up, lit by the sun alone ([#388](https://github.com/vdmkenny/openreliant/issues/388)) ([787a34c](https://github.com/vdmkenny/openreliant/commit/787a34c7896061a510cdce99006b58078fe4423f))
* ships dock at a station's port ([#321](https://github.com/vdmkenny/openreliant/issues/321)) ([9d14cd8](https://github.com/vdmkenny/openreliant/commit/9d14cd8f7e9cc376c061f9112acc7f4fbadee9cd))
* ships follow the mission's curves ([#319](https://github.com/vdmkenny/openreliant/issues/319)) ([7994c25](https://github.com/vdmkenny/openreliant/commit/7994c254bfefeb723b8d892a3575207434ebb4d9))
* ships jump out and jump in ([#311](https://github.com/vdmkenny/openreliant/issues/311)) ([2bb2dc6](https://github.com/vdmkenny/openreliant/commit/2bb2dc6a177c593301518578216786d16e71e988))
* ships launch from the Reliant, and the commands mission 1's launch needs ([#306](https://github.com/vdmkenny/openreliant/issues/306)) ([fe4022e](https://github.com/vdmkenny/openreliant/commit/fe4022e55313449fa1ad55bebc65ec9c554dc548))
* the AI tests its course against a ship's parts, and pulls out of a component by its firing arc ([#387](https://github.com/vdmkenny/openreliant/issues/387)) ([5de906b](https://github.com/vdmkenny/openreliant/commit/5de906b28c1143d30aaafdd9987ce8d9e19553d0))
* the director's camera flies the mission's curves ([#318](https://github.com/vdmkenny/openreliant/issues/318)) ([d57726d](https://github.com/vdmkenny/openreliant/commit/d57726d07ff32539f935e6d7af229486af0b4add))
* the escort point's marker ([#372](https://github.com/vdmkenny/openreliant/issues/372)) ([aed76b1](https://github.com/vdmkenny/openreliant/commit/aed76b1af10a3a3b57d2362a01b0ba7f6ce5b8b8)), closes [#312](https://github.com/vdmkenny/openreliant/issues/312)
* the game's variables start as a new campaign's, and those mission 1 uses are named ([#383](https://github.com/vdmkenny/openreliant/issues/383)) ([8bba5b5](https://github.com/vdmkenny/openreliant/commit/8bba5b5be5366c65b30e277ce64c6640124b7818))
* the launch's hangar keeps the ship on its retainer, rings, and flashes its beacons on it ([#343](https://github.com/vdmkenny/openreliant/issues/343)) ([127d3ab](https://github.com/vdmkenny/openreliant/commit/127d3aba4759b98d038e32a81ceb0d152362b599))
* the mission's events fire its triggers ([#308](https://github.com/vdmkenny/openreliant/issues/308)) ([6cf624b](https://github.com/vdmkenny/openreliant/commit/6cf624b32391142d888e97de0f9acdd79e1eba71))
* the mission's sun and nebula markers aim the sun, the lights and the nebula ([#384](https://github.com/vdmkenny/openreliant/issues/384)) ([b523cf5](https://github.com/vdmkenny/openreliant/commit/b523cf5a534b8a2df6794613b9bf73a7ebf6aafa))
* the nebulae are magnified smoothly ([#345](https://github.com/vdmkenny/openreliant/issues/345)) ([f61355f](https://github.com/vdmkenny/openreliant/commit/f61355fc2f2704c3f125047f5952013efd11b2d9))
* the objectives window shows the objectives and pages through them ([#379](https://github.com/vdmkenny/openreliant/issues/379)) ([3efa337](https://github.com/vdmkenny/openreliant/commit/3efa33766ef2fca82cad781b2281feb70c1442d0))
* the pilots speak by themselves on the radio ([#378](https://github.com/vdmkenny/openreliant/issues/378)) ([f804423](https://github.com/vdmkenny/openreliant/commit/f804423d8a5bdce0eb8a34341ed5266d892fbf09))
* the pilots' face films decode ([#354](https://github.com/vdmkenny/openreliant/issues/354)) ([ee948ad](https://github.com/vdmkenny/openreliant/commit/ee948ad7bd6a165e4f3363c875365c73e643cabc))
* the planets' atmospheres glow round their rims as a haze ([#348](https://github.com/vdmkenny/openreliant/issues/348)) ([4ec95a7](https://github.com/vdmkenny/openreliant/commit/4ec95a7fd30b0804957045070df556f3f963fe31))
* the player's ship lands on the Reliant ([#350](https://github.com/vdmkenny/openreliant/issues/350)) ([3780a1a](https://github.com/vdmkenny/openreliant/commit/3780a1aabb85396a574b599916121a15ee0ab11a))
* the radio's lines are heard ([#352](https://github.com/vdmkenny/openreliant/issues/352)) ([5568003](https://github.com/vdmkenny/openreliant/commit/55680035f525b89d67551a4577d268033bbb608a))
* the radio's menu pages to the wingmen, the enemy and the base ([#386](https://github.com/vdmkenny/openreliant/issues/386)) ([73c9c17](https://github.com/vdmkenny/openreliant/commit/73c9c170675a6013bd04786ce4a9ef6a687b2d13))
* the radio's window shows the speaker's face ([#356](https://github.com/vdmkenny/openreliant/issues/356)) ([3cab6c6](https://github.com/vdmkenny/openreliant/commit/3cab6c6c223b3e9fc237b1b07620ec5d1747b806))
* the Ripper lifts cargo pods onto the Mammoth ([#325](https://github.com/vdmkenny/openreliant/issues/325)) ([98d294d](https://github.com/vdmkenny/openreliant/commit/98d294dcde08b76498b9bd589e5351a1cb0d7845))
* the Ripper's pod glides between the ticks, and the tractor beams glow ([#344](https://github.com/vdmkenny/openreliant/issues/344)) ([840b2ab](https://github.com/vdmkenny/openreliant/commit/840b2abae732a6d730bf9b0b234a30bcbb5f5bb4))
* the sandbox is mission 0, a mission file played through the mission's start ([#302](https://github.com/vdmkenny/openreliant/issues/302)) ([8f9a795](https://github.com/vdmkenny/openreliant/commit/8f9a795719230406191279ddd325dc6fa0f3f649))
* the script VM runs a mission's threads, calls, clock and timers ([#296](https://github.com/vdmkenny/openreliant/issues/296)) ([63192ab](https://github.com/vdmkenny/openreliant/commit/63192ab0c3f30dba4290032223328fb2c6456209))
* the wingmen answer ATTACK MY TARGET, BACK OFF and HELP ME ([#380](https://github.com/vdmkenny/openreliant/issues/380)) ([52d7d6e](https://github.com/vdmkenny/openreliant/commit/52d7d6ec78672cc8d352903e75658b9ca1bc6255))
* what a jump shows: its trails, lights, burst and flare ([#375](https://github.com/vdmkenny/openreliant/issues/375)) ([85c1fe5](https://github.com/vdmkenny/openreliant/commit/85c1fe5e9fafd329e1f2aa3dba0c57a6b7aa5f11))
* write mission files and assemble their scripts ([#286](https://github.com/vdmkenny/openreliant/issues/286)) ([88ef23c](https://github.com/vdmkenny/openreliant/commit/88ef23c37fad77e027e243ac7ca199a81ac7b1c5))


### Fixes

* a point in front of the camera's plane no longer overflows the display's pixels ([#327](https://github.com/vdmkenny/openreliant/issues/327)) ([723cc58](https://github.com/vdmkenny/openreliant/commit/723cc5879480dd9cf844fa1be1a8fcba0a5fa3a3))
* capital ships turn flat, as the executable's flight stats have them ([#323](https://github.com/vdmkenny/openreliant/issues/323)) ([830c803](https://github.com/vdmkenny/openreliant/commit/830c803ec88b0e628ec9fa8923ac9c6c2b6b62a1))
* F2, F3 and F4 work in the sandbox alone ([#393](https://github.com/vdmkenny/openreliant/issues/393)) ([305f781](https://github.com/vdmkenny/openreliant/commit/305f7811f42ba1d9d18ddf4f30310c3fda7bda50))
* mission 1's ambush ends, with the torpedoes flying and the players counted ([#367](https://github.com/vdmkenny/openreliant/issues/367)) ([a080117](https://github.com/vdmkenny/openreliant/commit/a080117506047cb936a1dda3eca8cc15188bc5cd))
* the hangar's beacons flash on the launching ship's hull ([#347](https://github.com/vdmkenny/openreliant/issues/347)) ([93ed976](https://github.com/vdmkenny/openreliant/commit/93ed97682027dd4e3ce8f606e8c092494006ca35))
* the sandbox's capital ships hold their fire until the wing is out ([#336](https://github.com/vdmkenny/openreliant/issues/336)) ([8baa2d2](https://github.com/vdmkenny/openreliant/commit/8baa2d2df3b8a955012139033791aaa90558e87b))


### Documentation

* a Mammoth's cargo slots are hidden by the mission's script ([#374](https://github.com/vdmkenny/openreliant/issues/374)) ([a7efcad](https://github.com/vdmkenny/openreliant/commit/a7efcade8f3643e840773ef624cd43c8f35bfbe6)), closes [#324](https://github.com/vdmkenny/openreliant/issues/324)
* a shorter README status, with the graphics and rumble ([#394](https://github.com/vdmkenny/openreliant/issues/394)) ([a9c5185](https://github.com/vdmkenny/openreliant/commit/a9c5185e14d8962724888b64a388ab10705d9d7b))
* point the gaps the closed issues left at the open ones ([#389](https://github.com/vdmkenny/openreliant/issues/389)) ([0c940ef](https://github.com/vdmkenny/openreliant/commit/0c940ef6294573185ea031e32f769c160793afea))
* the README's status is mission 1 played through, and how to start it ([#392](https://github.com/vdmkenny/openreliant/issues/392)) ([9726c5e](https://github.com/vdmkenny/openreliant/commit/9726c5e35cacbb125155bdf3ec643d7a4025e927))

## [0.4.0](https://github.com/vdmkenny/openreliant/compare/v0.3.0...v0.4.0) (2026-09-25)


### Features

* a capital ship's engine exhaust burns the player's ship ([#273](https://github.com/vdmkenny/openreliant/issues/273)) ([da7fdd4](https://github.com/vdmkenny/openreliant/commit/da7fdd43ff332f07347146e1e28cf6f40f856644))
* a smooth, crisp sun and lens flares ([#275](https://github.com/vdmkenny/openreliant/issues/275)) ([124466f](https://github.com/vdmkenny/openreliant/commit/124466f226ee0c74a33a4e1fc1bb7d028a3dc376))
* blind fire aims the player's shots at the lead cursor ([#251](https://github.com/vdmkenny/openreliant/issues/251)) ([cd47041](https://github.com/vdmkenny/openreliant/commit/cd47041c88e57a58a94574019516df71da30884b)), closes [#183](https://github.com/vdmkenny/openreliant/issues/183)
* objects the orders place glide on between the ticks ([#274](https://github.com/vdmkenny/openreliant/issues/274)) ([98ee211](https://github.com/vdmkenny/openreliant/commit/98ee2112501e143af93052ada12f229653b7c73f))
* steering by the mouse ([#276](https://github.com/vdmkenny/openreliant/issues/276)) ([7ab1e92](https://github.com/vdmkenny/openreliant/commit/7ab1e92bb3bdb3ec6e49397b1f34aa2d41687c8f))
* the chase view's sight, blind fire mark and target pointer ([#260](https://github.com/vdmkenny/openreliant/issues/260)) ([f2765db](https://github.com/vdmkenny/openreliant/commit/f2765db35736ad8d1656dafb51bccef731f55406)), closes [#182](https://github.com/vdmkenny/openreliant/issues/182)
* the cloak ([#267](https://github.com/vdmkenny/openreliant/issues/267)) ([636de88](https://github.com/vdmkenny/openreliant/commit/636de8882530e9af82572057881359aa0728d779))
* the damage window shows the weapons, engines and shields ([#255](https://github.com/vdmkenny/openreliant/issues/255)) ([08d4912](https://github.com/vdmkenny/openreliant/commit/08d49124bc10925f999c6dec69c0b0aa535f53b1)), closes [#96](https://github.com/vdmkenny/openreliant/issues/96)
* the display shakes and the view reddens as the player is hit ([#259](https://github.com/vdmkenny/openreliant/issues/259)) ([00fa29b](https://github.com/vdmkenny/openreliant/commit/00fa29b4604d5f87fad7d91f0ec0d6519f44beed)), closes [#236](https://github.com/vdmkenny/openreliant/issues/236)
* the display's sounds for its windows, keys and warnings ([#258](https://github.com/vdmkenny/openreliant/issues/258)) ([b5ab30f](https://github.com/vdmkenny/openreliant/commit/b5ab30f185e5bb2ce7554779d520e4c0c02eb206))
* the gunnery display and choosing the guns ([#247](https://github.com/vdmkenny/openreliant/issues/247)) ([2177fed](https://github.com/vdmkenny/openreliant/commit/2177fed6ec624850039a3febef0d502af3a88731)), closes [#92](https://github.com/vdmkenny/openreliant/issues/92)
* the Nova Cannon charges and strikes ([#250](https://github.com/vdmkenny/openreliant/issues/250)) ([c719f50](https://github.com/vdmkenny/openreliant/commit/c719f50d1635e329504708d22b00fe176ce4ab77))
* the pilot ejects, and is rescued, captured or shot down ([#270](https://github.com/vdmkenny/openreliant/issues/270)) ([522328a](https://github.com/vdmkenny/openreliant/commit/522328adb51effbab3e1b70678f134dd86794808))
* the rest of the explosions ([#261](https://github.com/vdmkenny/openreliant/issues/261)) ([f368a31](https://github.com/vdmkenny/openreliant/commit/f368a31691fa77f7170736c0c1b47b5f367a169f))
* the wing status window, and wingmen in the sandbox ([#257](https://github.com/vdmkenny/openreliant/issues/257)) ([48a1a7b](https://github.com/vdmkenny/openreliant/commit/48a1a7b185989d1f690374228a2d98764af4ae7b)), closes [#100](https://github.com/vdmkenny/openreliant/issues/100)


### Fixes

* a shot keeps its candidate parts by number ([#254](https://github.com/vdmkenny/openreliant/issues/254)) ([2568f14](https://github.com/vdmkenny/openreliant/commit/2568f14e5cf97c934aa2bd7a8d376afea9d08b0e)), closes [#253](https://github.com/vdmkenny/openreliant/issues/253)
* the player's schematic keeps its place while shaken. ([00fa29b](https://github.com/vdmkenny/openreliant/commit/00fa29b4604d5f87fad7d91f0ec0d6519f44beed))


### Documentation

* a contributing guide for people and coding agents ([#252](https://github.com/vdmkenny/openreliant/issues/252)) ([0cbd044](https://github.com/vdmkenny/openreliant/commit/0cbd0443b25341e3e59754d9424593fe2f9593fc)), closes [#249](https://github.com/vdmkenny/openreliant/issues/249)
* what keeps the hit's red away ([#272](https://github.com/vdmkenny/openreliant/issues/272)) ([f36690c](https://github.com/vdmkenny/openreliant/commit/f36690c3a52b8194e8bafd1f826b884de92edb59))

## [0.3.0](https://github.com/vdmkenny/openreliant/compare/v0.2.0...v0.3.0) (2026-09-24)


### Features

* a component's destruction ([#227](https://github.com/vdmkenny/openreliant/issues/227)) ([a2f9ec1](https://github.com/vdmkenny/openreliant/commit/a2f9ec147927744977e760b072295cf1efb6efc5))
* a component's hit bursts into orange puffs ([#240](https://github.com/vdmkenny/openreliant/issues/240)) ([52ad22a](https://github.com/vdmkenny/openreliant/commit/52ad22a9bae98886bd799538b497f6a663f66393)), closes [#40](https://github.com/vdmkenny/openreliant/issues/40)
* a field of rocks in the sandbox ([#241](https://github.com/vdmkenny/openreliant/issues/241)) ([563c0fe](https://github.com/vdmkenny/openreliant/commit/563c0fecfba9fd4b7c79b431d96b4b9bea40a387))
* burning wrecks and electric rays ([#235](https://github.com/vdmkenny/openreliant/issues/235)) ([04085dd](https://github.com/vdmkenny/openreliant/commit/04085dd33f941ee29b4a6432a5e1c189c3a6ef07))
* capital ships split in two ([#230](https://github.com/vdmkenny/openreliant/issues/230)) ([c15bd1d](https://github.com/vdmkenny/openreliant/commit/c15bd1d48d7ae0eb75aede3c25cff3c4bbd8ced1))
* capital ships' shields glow where struck ([#231](https://github.com/vdmkenny/openreliant/issues/231)) ([e8ef948](https://github.com/vdmkenny/openreliant/commit/e8ef948d73d3998bc8e3daa6d8705b37b06f646b)), closes [#179](https://github.com/vdmkenny/openreliant/issues/179)
* fade fireballs out as they finish ([#200](https://github.com/vdmkenny/openreliant/issues/200)) ([f768c92](https://github.com/vdmkenny/openreliant/commit/f768c920a93894890ce93eac24aa907d3973bac2))
* gamma-correct lighting ([#199](https://github.com/vdmkenny/openreliant/issues/199)) ([97c8429](https://github.com/vdmkenny/openreliant/commit/97c84299a8c4047c9e73c7122ed129d30a5c5202))
* guns flash at the muzzle as they fire ([#242](https://github.com/vdmkenny/openreliant/issues/242)) ([b683a9c](https://github.com/vdmkenny/openreliant/commit/b683a9c270d983c3cb867137e032cd56fc1b3f0f)), closes [#63](https://github.com/vdmkenny/openreliant/issues/63)
* install the full game from both discs ([#205](https://github.com/vdmkenny/openreliant/issues/205)) ([f7e662d](https://github.com/vdmkenny/openreliant/commit/f7e662ddde9079ec36d5427f1f4e48f6e952df93))
* missiles ([#215](https://github.com/vdmkenny/openreliant/issues/215)) ([3044c9d](https://github.com/vdmkenny/openreliant/commit/3044c9da3a1834381e6e4926e4f3b24aa252b98e))
* openreliant --version ([#204](https://github.com/vdmkenny/openreliant/issues/204)) ([d29c304](https://github.com/vdmkenny/openreliant/commit/d29c304fe9f0a5d3ef4154da381ffbe43fa2bbf5))
* shadows from the key lights ([#197](https://github.com/vdmkenny/openreliant/issues/197)) ([55686eb](https://github.com/vdmkenny/openreliant/commit/55686ebc7271e4f7ca967c7d82687cfc4ab89c47))
* shots strike the parts of capital ships ([#222](https://github.com/vdmkenny/openreliant/issues/222)) ([9773acc](https://github.com/vdmkenny/openreliant/commit/9773acc5ce8bf41a2baac6e739fe49b36dfb756e))
* the AI's avoidance ([#217](https://github.com/vdmkenny/openreliant/issues/217)) ([cbb59fe](https://github.com/vdmkenny/openreliant/commit/cbb59fefb092e7832bf6e55081ee880e5e671a54))
* the controller rumbles with the game's force feedback ([#245](https://github.com/vdmkenny/openreliant/issues/245)) ([ce9f27d](https://github.com/vdmkenny/openreliant/commit/ce9f27df2b1c7786f96555d7c1f28d6ec40d3484)), closes [#83](https://github.com/vdmkenny/openreliant/issues/83) [#118](https://github.com/vdmkenny/openreliant/issues/118)
* the levels of detail reach as far as the high setting's, and the finer ones further ([#224](https://github.com/vdmkenny/openreliant/issues/224)) ([fe134e8](https://github.com/vdmkenny/openreliant/commit/fe134e8c2e8498f50b6c1e0d97728fdf6e322bd9))
* the missile window ([#216](https://github.com/vdmkenny/openreliant/issues/216)) ([41a493b](https://github.com/vdmkenny/openreliant/commit/41a493bff77e2eb9d2739e3fda5a441dbdc91119))
* the pause menu ([#212](https://github.com/vdmkenny/openreliant/issues/212)) ([8fc47a1](https://github.com/vdmkenny/openreliant/commit/8fc47a1a39be74811aaf33f97838fa02dfef021e))
* the screen's flash and bodies among the burning bits ([#237](https://github.com/vdmkenny/openreliant/issues/237)) ([8234872](https://github.com/vdmkenny/openreliant/commit/8234872751ae28f583b0de4aa5dbf6e1d94f5ded))
* the turrets ([#221](https://github.com/vdmkenny/openreliant/issues/221)) ([9e5d1ff](https://github.com/vdmkenny/openreliant/commit/9e5d1ffdbeb4151ef3d2fec9fceef45baa97f35e))


### Fixes

* every part node hangs in its root's child list ([#228](https://github.com/vdmkenny/openreliant/issues/228)) ([0f0481c](https://github.com/vdmkenny/openreliant/commit/0f0481c5c9a07691c27bc71a1ba6e3ce7479a2b5))
* missiles hurt the player's raised shields ([#243](https://github.com/vdmkenny/openreliant/issues/243)) ([86c1c9a](https://github.com/vdmkenny/openreliant/commit/86c1c9a65f44b00bfb720bae020e9581d28d5b46)), closes [#214](https://github.com/vdmkenny/openreliant/issues/214)


### Documentation

* separate user guide and rewrite documentation with concise, natural phrasing ([#229](https://github.com/vdmkenny/openreliant/issues/229)) ([ed481db](https://github.com/vdmkenny/openreliant/commit/ed481dbab7cab794b7738475fb3fe511c3ce0260))

## [0.2.0](https://github.com/vdmkenny/openreliant/compare/v0.1.0...v0.2.0) (2026-09-23)


### Features

* a component takes damage and is destroyed ([#148](https://github.com/vdmkenny/openreliant/issues/148)) ([185d9c6](https://github.com/vdmkenny/openreliant/commit/185d9c6593339369b0a82cf9d47893ec1e6e8f46))
* a help page for the command line ([#166](https://github.com/vdmkenny/openreliant/issues/166)) ([e2f9b14](https://github.com/vdmkenny/openreliant/commit/e2f9b14924639798ad03bd828cb06b458a27b79d))
* an object lists its model's components ([#147](https://github.com/vdmkenny/openreliant/issues/147)) ([539116b](https://github.com/vdmkenny/openreliant/commit/539116b4ac93e62b27a6060586eac85c649e3dc4))
* count the pilot's kills ([#189](https://github.com/vdmkenny/openreliant/issues/189)) ([60e59c5](https://github.com/vdmkenny/openreliant/commit/60e59c5c9a0333e8de2a239bb6158bbc763837f5))
* explosion effects: particles, fireballs, debris, shockwaves, break-up and sparks ([#172](https://github.com/vdmkenny/openreliant/issues/172)) ([941e635](https://github.com/vdmkenny/openreliant/commit/941e635c5fea1dc95df90e3a1f6840b2824f4a2b))
* fuller explosions ([#174](https://github.com/vdmkenny/openreliant/issues/174)) ([9b0a120](https://github.com/vdmkenny/openreliant/commit/9b0a120708cecb675928b45004be16d34955cb95))
* objects collide, and shove each other ([#145](https://github.com/vdmkenny/openreliant/issues/145)) ([f906227](https://github.com/vdmkenny/openreliant/commit/f9062271b708e3ae5468eb517478f8538745acab))
* pick and draw the player's target ([#184](https://github.com/vdmkenny/openreliant/issues/184)) ([56ae68b](https://github.com/vdmkenny/openreliant/commit/56ae68b2d5a15849c24721812d7426f4e0bbbfa0))
* port the order system and steering ([#142](https://github.com/vdmkenny/openreliant/issues/142)) ([aa775a3](https://github.com/vdmkenny/openreliant/commit/aa775a30932b15281ed784d6336ded858f52e44e))
* shield flares and hull hit sounds ([#180](https://github.com/vdmkenny/openreliant/issues/180)) ([dcda937](https://github.com/vdmkenny/openreliant/commit/dcda937b90c6bf90faa70bdb52eaa9be9fa634c4))
* ships are destroyed when their armour runs out ([#169](https://github.com/vdmkenny/openreliant/issues/169)) ([0791403](https://github.com/vdmkenny/openreliant/commit/07914039e227c1927cfed28fe9af5e33d2e07398)), closes [#41](https://github.com/vdmkenny/openreliant/issues/41)
* ships carry the guns their models hold ([#149](https://github.com/vdmkenny/openreliant/issues/149)) ([a2c66c5](https://github.com/vdmkenny/openreliant/commit/a2c66c5c4fd010aded4f5243e548aad47c10630e))
* ships fire the guns they carry ([#152](https://github.com/vdmkenny/openreliant/issues/152)) ([a5f9694](https://github.com/vdmkenny/openreliant/commit/a5f9694031bc9e66d55bf15fafb3ea8cf3cb830d))
* ships hit a capital ship's hull, and the hit hurts ([#146](https://github.com/vdmkenny/openreliant/issues/146)) ([eade58d](https://github.com/vdmkenny/openreliant/commit/eade58d85527fba31da2f8e03243cd417d6740ec))
* shots fly, hit, and are drawn as the game draws them ([#156](https://github.com/vdmkenny/openreliant/issues/156)) ([a2b59f5](https://github.com/vdmkenny/openreliant/commit/a2b59f59babd1bf1bdb5005edcd18931d2fee9f3))
* smoke and fireballs from damaged ships ([#193](https://github.com/vdmkenny/openreliant/issues/193)) ([51f741b](https://github.com/vdmkenny/openreliant/commit/51f741bf8728aacfe631215d22518392b9e4bfcc))
* smooth explosion effects between ticks ([#175](https://github.com/vdmkenny/openreliant/issues/175)) ([59541e9](https://github.com/vdmkenny/openreliant/commit/59541e9ba10962cee35597d8c241ba1fa171f47b))
* sound through OpenAL Soft, with HRTF, reverbs and a master bus ([#165](https://github.com/vdmkenny/openreliant/issues/165)) ([7a2ddb0](https://github.com/vdmkenny/openreliant/commit/7a2ddb0139886cd3f4b603511faeaacc17ae9f6f))
* sound, faithful to the original, through SDL3 ([#163](https://github.com/vdmkenny/openreliant/issues/163)) ([ab06271](https://github.com/vdmkenny/openreliant/commit/ab062719d5912995a37022eef0d4ff8e0b6c45df))
* the Fight order and its combat maneuvers ([#177](https://github.com/vdmkenny/openreliant/issues/177)) ([10a199e](https://github.com/vdmkenny/openreliant/commit/10a199e91dd80c44f96f6f20f1ccc3f3c7069f91))
* the object array, with the Reliant and a Coalition wing in the sandbox ([#137](https://github.com/vdmkenny/openreliant/issues/137)) ([fc725bf](https://github.com/vdmkenny/openreliant/commit/fc725bfa46288d16c6281da16181a198659d6638))
* the radar's contacts ([#190](https://github.com/vdmkenny/openreliant/issues/190)) ([d2fcdd5](https://github.com/vdmkenny/openreliant/commit/d2fcdd5dca370ea1511769a707d913f583d66c3d))
* the target display and the ship status indicator's armour ([#188](https://github.com/vdmkenny/openreliant/issues/188)) ([5f2fc17](https://github.com/vdmkenny/openreliant/commit/5f2fc17ddde550c103402019fc9fd3211b981caf))


### Fixes

* build OpenAL Soft optimized so HRTF keeps up with gunfire ([#173](https://github.com/vdmkenny/openreliant/issues/173)) ([03dd6c1](https://github.com/vdmkenny/openreliant/commit/03dd6c118964702b8e4187cf89c36910172581d8)), closes [#170](https://github.com/vdmkenny/openreliant/issues/170)
* scale damage by the difficulty setting ([#178](https://github.com/vdmkenny/openreliant/issues/178)) ([c1f2fd1](https://github.com/vdmkenny/openreliant/commit/c1f2fd16fd9d92a689b04365c21e65f722176ecd)), closes [#176](https://github.com/vdmkenny/openreliant/issues/176)
* start the sandbox's Sabres 150000 off ([#161](https://github.com/vdmkenny/openreliant/issues/161)) ([10517ea](https://github.com/vdmkenny/openreliant/commit/10517ea526e1b33e02b2a989b667f16810d00944))
* start the sandbox's Sabres further off ([#160](https://github.com/vdmkenny/openreliant/issues/160)) ([bfce022](https://github.com/vdmkenny/openreliant/commit/bfce0222f299efe2a295618c24bdf068d59779ff))

## [0.1.0](https://github.com/vdmkenny/openreliant/compare/v0.0.1...v0.1.0) (2026-09-22)


### Features

* blinking lights cast light, and every light shows its lamp ([#126](https://github.com/vdmkenny/openreliant/issues/126)) ([ae7a01b](https://github.com/vdmkenny/openreliant/commit/ae7a01b296689f5ae4f185785bc162d1d9e7ddb0))
* finish object_move and add knocks ([#121](https://github.com/vdmkenny/openreliant/issues/121)) ([344fb35](https://github.com/vdmkenny/openreliant/commit/344fb3570a95419209863cba770ca31e2abaea7b))
* install the game's files from your discs ([#112](https://github.com/vdmkenny/openreliant/issues/112)) ([60fd69d](https://github.com/vdmkenny/openreliant/commit/60fd69d19cff7d13b28229cf5fe633feb2eca574))
* joysticks and gamepads ([#116](https://github.com/vdmkenny/openreliant/issues/116)) ([8120219](https://github.com/vdmkenny/openreliant/commit/8120219a0ba763868439be217d55e210178971c7))
* light each pixel with the game's own lights ([#125](https://github.com/vdmkenny/openreliant/issues/125)) ([2c1bac4](https://github.com/vdmkenny/openreliant/commit/2c1bac4404701579cf7cd6232690c62426a10e5b))
* part animation, drawn between simulation steps ([#128](https://github.com/vdmkenny/openreliant/issues/128)) ([a931f1f](https://github.com/vdmkenny/openreliant/commit/a931f1faccf139eeabded9e582abf87b11a3bb28))
* the power distribution ([#124](https://github.com/vdmkenny/openreliant/issues/124)) ([7231d46](https://github.com/vdmkenny/openreliant/commit/7231d468487bb670024e5f2bea9785e880d0ab2d))


### Fixes

* commit an object's next place where the game does ([#120](https://github.com/vdmkenny/openreliant/issues/120)) ([8cb1956](https://github.com/vdmkenny/openreliant/commit/8cb19560f303d2fcd8f4dbc452afb31b113c802f))
* orthonormalize each object's orientation in turn, as the game does ([#123](https://github.com/vdmkenny/openreliant/issues/123)) ([c73d117](https://github.com/vdmkenny/openreliant/commit/c73d1172ed04467ba15d7f05dc1d3235b62a02f7))


### Documentation

* describe OpenReliant as a faithful reimplementation on SDL3 and Vulkan ([#108](https://github.com/vdmkenny/openreliant/issues/108)) ([d451d23](https://github.com/vdmkenny/openreliant/commit/d451d238b0d3fd14e808f12132c9a6a3aa098f41))
* the software device draws the display's text ([#129](https://github.com/vdmkenny/openreliant/issues/129)) ([a45c43c](https://github.com/vdmkenny/openreliant/commit/a45c43cc837d79cfb2cc737009f851626e327248))

## 0.0.1 (2026-09-22)


### Documentation

* describe the flying sandbox and the release builds in the README ([a033728](https://github.com/vdmkenny/openreliant/commit/a033728ab9349116056454a5f7e0a34dac082f90))
* rewrite the README status and download instructions in plain language ([6f76d3c](https://github.com/vdmkenny/openreliant/commit/6f76d3ccffd3c59ad90aef7d3208145cd3ba396b))
* say the sandbox is what OpenReliant runs as for now ([ea24b1a](https://github.com/vdmkenny/openreliant/commit/ea24b1a229d94e3daa8d2ac74277b199fc647e05))
