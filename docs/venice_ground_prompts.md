# Venice facades and ground textures: prompts, round 2

Use the same rules as `facade_prompts.md` for the facades. Paste the **facade rules** block before each facade prompt. Each tile is one seamless, flat, front-on block of middle floors, with windows clearly darker than the wall.

> Seamless tileable texture, perfectly flat orthographic front elevation of a building facade, viewed straight on with no perspective and no vanishing point, filling the whole square edge to edge, no sky, no ground, no street, no people, no signage or text, soft even overcast light, no cast shadows, no vignette, photographic detail, 1920s period architecture, square 1:1, 1024×1024.

**Negative prompt:** perspective, angled view, sky, ground, street, people, cars, text, signs, logos, watermark, border, frame, vignette, strong shadows, lens distortion, modern glass, air conditioners, satellite dishes

Venice has about 6,400 real buildings, and each one now wears the same Gothic palazzo front. That palazzo should stay, but only for the grand houses along the Grand Canal. Most of Venice is plain plaster houses in many faded colours. The game tints each building slightly, so the colours below only need to be a starting point.

---

## Venezia: facades

**V1. `fac_ven_plaster_ochre.jpg`: ordinary Venetian house, ochre** *(Tile = 3 storeys × 3 bays, about 9 m)*
> Ordinary Venetian residential house in faded ochre-yellow lime plaster, three identical storeys, three narrow rectangular windows per storey with plain white Istrian stone frames and sills, dark glass, dark-green wooden shutters folded open, damp tide-stains and patches where the plaster has flaked to reveal old red brick.

**V2. `fac_ven_plaster_rose.jpg`: ordinary Venetian house, rose and terracotta** *(Tile = 3 storeys × 4 bays, about 10 m)*
> Modest Venetian house in sun-faded rose-pink and terracotta lime plaster, three storeys, four small rectangular windows per storey with thin white stone surrounds, dark glass, some windows with closed brown louvred shutters, uneven patchy plaster and soft vertical water stains below each sill.

**V3. `fac_ven_brick.jpg`: bare brick, poorer quarter** *(Tile = 3 storeys × 3 bays, about 9 m)*
> Plain Venetian house wall of old exposed thin red-orange brick with wide crumbling lime mortar and traces of lost plaster, three storeys, three small square windows per storey with worn white stone sills and simple arched brick heads, dark glass, salt bloom near the joints.

**V4. `fac_ven_renaissance.jpg`: Renaissance palazzo** *(Tile = 3 storeys × 5 bays, about 12 m)*
> Venetian Renaissance palazzo facade in pale grey and cream Istrian stone, three storeys, five round-arched windows per storey separated by flat classical pilasters, dark glass, a thin carved string course between floors, light weathering and soft grey streaks.

**V5. `fac_ven_balcony.jpg`: house with balconies and an altana mood** *(Tile = 3 storeys × 3 bays, about 9 m)*
> Venetian townhouse in faded dusty-red plaster, three storeys, three tall windows per storey with white stone frames, a small white stone balcony with turned balusters under the middle window of every storey, dark glass, green shutters, peeling plaster and soft lagoon damp at the edges.

*Optional roof:* **`roof_ven_coppi.jpg`**: Venetian curved terracotta roof tiles *(Tile = about 5 m)*
> Seamless top-down view of a Venetian roof covered in old curved terracotta coppi tiles, mixed orange, brick-red and brown, patches of lichen and dark weathering, a few slipped tiles, even overcast light, square 1:1, 1024×1024.

---

## Ground textures (every city)

The ground is now a painted map, and a small detail texture sits on top of it to add grain when you fly low. The map supplies all the colour and layout, so these textures should be:

- **Top-down and seamless**, viewed straight down.
- **Mid-tone and low in contrast, with muted colour** (close to the tone of the ground they sit on). A bright, high-contrast image will show as an obvious repeating grid.
- **Even in light**, with no shadows from the sun, no objects, no puddles and no single striking feature that the eye can spot repeating.

Paste this before each ground prompt:

> Seamless tileable ground texture, photographed straight down from directly above, orthographic, no perspective, filling the whole square edge to edge, even soft overcast light, no shadows, no objects, no people, no puddles, no text, uniform low-contrast mid-tone surface with fine natural detail, square 1:1, 1024×1024.

**Negative prompt:** perspective, horizon, shadows, objects, leaves piles, cars, road markings, text, border, vignette, high contrast, single focal feature

**G1. `gnd_ven_masegni.jpg`: Venice campo paving** *(Tile = about 22 m)*
> Venetian street paving of large grey trachyte flagstones (masegni) laid in long staggered rows, each stone roughly 1 by 0.5 metres, worn smooth with faint chiselled grooves, thin dark joints, subtle warm-grey variation from stone to stone.

**G2. `gnd_setts.jpg`: Paris and London granite setts** *(Tile = about 22 m)*
> Old European street of small square grey granite setts laid in gently curving fan-shaped arcs, worn rounded tops, narrow dark joints, faint sooty grime, muted cool-grey tones.

**G3. `gnd_calcada.jpg`: Lisbon and Rio mosaic pavement** *(Tile = about 22 m)*
> Portuguese calçada mosaic pavement of small hand-cut white limestone cubes with a soft wavy pattern of black basalt cubes, slightly uneven, worn and faintly dirty, low contrast between the stones.

**G4. `gnd_pedemoleque.jpg`: Ouro Preto and Salvador colonial stone street** *(Tile = about 22 m)*
> Brazilian colonial street of irregular rounded river stones and rough quartzite slabs (pé-de-moleque), packed with red-brown earth between the stones, sparse thin grass in the joints, warm muted ochre and grey tones.

**G5. `gnd_cairo_dust.jpg`: Cairo streets** *(Tile = about 22 m)*
> Packed sandy earth street in an old desert city, pale dusty beige with faint cart ruts, scattered fine gravel and small worn stones, very low contrast, sun-bleached.

**G6. `gnd_fields.jpg`: farmland detail, all countryside** *(Tile = about 16 m)*
> Close detail of farmland seen from directly above, fine rows of low crops and soil in muted green-brown, gentle irregular variation, no field edges, no tractor tracks, very low contrast.

**G7. `gnd_meadow.jpg`: parks and meadows** *(Tile = about 16 m)*
> Short summer meadow grass seen from directly above, mixed greens with tiny scattered clover and dry patches, fine even texture, no flowers in clumps, very low contrast.

---

Save them in `assets/textures/` under these names. Tell me which ones you've made, and I'll add the facades to the texture arrays and give Venice a realistic mix: palazzi on the Grand Canal and the plain plaster and brick houses everywhere else. I'll also give each city its own ground texture.
