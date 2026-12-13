# Facade and roof texture prompts — Wings over Brasil

Use these prompts to make textures for the city buildings. The building shader repeats each texture across the walls in world space, so every texture must be a **seamless, flat, front-on tile**: the left edge has to join the right edge, and the top edge has to join the bottom.

## Rules for every facade (paste this before each prompt)

> Seamless tileable texture, perfectly flat orthographic front elevation of a building facade, viewed straight on with no perspective and no vanishing point, filling the whole square edge to edge, no sky, no ground, no street, no people, no signage or text, soft even overcast light, no cast shadows, no vignette, photographic detail, 1920s period architecture, square 1:1, 1024×1024.

**Negative prompt** (where the tool takes one):

> perspective, angled view, sky, ground, street, people, cars, text, signs, logos, watermark, border, frame, vignette, strong shadows, lens distortion, modern glass, air conditioners, satellite dishes

### Why these rules matter
- **One tile is one block of floors that repeats.** Ground floors, shopfronts, cornices and rooflines all break the repeat, so every prompt asks for middle floors only.
- **Windows should be clearly darker than the wall.** At night the shader lights the dark parts of the facade, so pale or reflective glass will never light up.
- **Keep the wall colour fairly natural.** The game tints each building slightly, and a very saturated base fights that tint.
- If a result doesn't tile, run it through an offset-and-heal pass (Photoshop Offset filter or GIMP's "Tile Seamless") before saving.

Save the files in `assets/textures/` under the names given. Tell me which ones you make, and I'll add them to the shader and set the real-world size for each one (shown as *Tile =* below).

---

## Nova York

**1. `fac_ny_brick.jpg` — brick tenement / walk-up** *(Tile = 4 storeys × 5 bays, about 14 m)*
> Red-brown common brick walk-up apartment building, four identical middle storeys, five evenly spaced tall sash windows per storey with dark glass, stone lintels and sills, slight soot staining running down beneath the sills, weathered mortar.

**2. `fac_ny_deco.jpg` — Art Deco office tower** *(Tile = 4 storeys × 6 bays, about 14 m)*
> 1920s Art Deco skyscraper shaft in pale buff limestone and tan brick, strong vertical piers running the full height, recessed dark-glass windows in vertical strips, dark bronze spandrel panels with subtle chevron relief between floors.

**3. `fac_ny_castiron.jpg` — cast-iron loft** *(Tile = 4 storeys × 5 bays, about 14 m)*
> 19th-century New York cast-iron loft building painted off-white and grey, repeating Corinthian columns framing large dark multi-pane windows, iron beams between floors, chipped paint and faint rust streaks.

**4. `fac_ny_brownstone.jpg` — brownstone row house** *(Tile = 3 storeys × 3 bays, about 10 m)*
> Brownstone row-house facade in chocolate-brown sandstone, three upper storeys, three tall windows per storey with carved stone hoods, dark glass, smooth weathered stone.

## London

**5. `fac_lon_stock.jpg` — London stock brick terrace** *(Tile = 3 storeys × 4 bays, about 10 m)*
> Georgian London terrace in yellow-grey London stock brick darkened by coal soot, three middle storeys, four tall white-painted sash windows per storey with dark glass, flat gauged-brick arches above the windows.

**6. `fac_lon_portland.jpg` — Portland stone civic building** *(Tile = 3 storeys × 5 bays, about 12 m)*
> Edwardian Portland stone office building, pale grey-white rusticated stone blocks streaked with soot, five tall windows per storey with dark glass and carved keystones, a thin stone string course between floors.

## Paris

**7. `fac_par_haussmann.jpg` — Haussmann apartment block** *(Tile = 3 storeys × 5 bays, about 11 m)*
> Parisian Haussmann apartment facade in cream ashlar limestone, three middle storeys, five tall French windows per storey with dark glass and grey-painted shutters folded back, a continuous black wrought-iron balcony along one floor, fine stone joints.

## Lisboa

**8. `fac_lis_azulejo.jpg` — tiled Lisbon facade** *(Tile = 3 storeys × 4 bays, about 10 m)*
> Lisbon apartment building faced entirely in blue-and-white patterned azulejo ceramic tiles, three storeys, four tall windows per storey framed in white stone, dark glass, small iron balconies, a few cracked and missing tiles.

**9. `fac_lis_pombaline.jpg` — Pombaline plaster** *(Tile = 3 storeys × 4 bays, about 10 m)*
> Pombaline Lisbon building in faded ochre-yellow lime plaster, three identical storeys, four tall windows per storey with plain stone surrounds and dark glass, peeling and patchy plaster.

## Venezia

**10. `fac_ven_gothic.jpg` — Venetian palazzo** *(Tile = 3 storeys × 4 bays, about 10 m)*
> Venetian palazzo facade in weathered salmon-pink stucco, three storeys, four pointed Gothic-arched windows per storey in white Istrian stone, dark glass, damp staining, patches of exposed old brick where the stucco has fallen away.

## Cairo

**11. `fac_cai_mashrabiya.jpg` — old Cairo house** *(Tile = 3 storeys × 3 bays, about 10 m)*
> Old Cairo townhouse in sand-coloured limestone and dusty plaster, three storeys, small dark windows, projecting dark-brown carved wooden mashrabiya lattice screens on the upper floor, dust and sun-bleaching.

**12. `fac_cai_belle.jpg` — downtown Cairo, 1920s** *(Tile = 3 storeys × 5 bays, about 11 m)*
> 1920s Khedivial downtown Cairo apartment block in pale ochre stucco with European neoclassical detailing, five tall shuttered windows per storey, dark glass, small iron balconies, dusty and sun-faded.

## Brasil

**13. `fac_rio_eclectic.jpg` — Rio / São Paulo eclectic** *(Tile = 3 storeys × 4 bays, about 10 m)*
> 1920s Rio de Janeiro eclectic-style building in pastel green lime plaster, three storeys, four tall windows per storey with white moulded surrounds and dark-green louvred shutters, dark glass, tropical mildew staining.

**14. `fac_sp_commercial.jpg` — São Paulo 1920s commercial block** *(Tile = 4 storeys × 5 bays, about 14 m)*
> 1920s São Paulo commercial building in grey-beige rendered concrete, four identical storeys, five wide dark windows per storey divided into small panes, simple horizontal cornice bands, light grime.

**15. `fac_colonial.jpg` — colonial Ouro Preto / Salvador** *(Tile = 2 storeys × 3 bays, about 8 m)*
> Portuguese colonial Brazilian townhouse, whitewashed lime walls, two storeys, three tall windows per storey with thick timber frames painted deep blue, dark interiors, small wrought-iron balconies, worn and uneven plaster.

**16. `fac_salvador_pastel.jpg` — Pelourinho pastel** *(Tile = 2 storeys × 3 bays, about 8 m)*
> Salvador Pelourinho colonial facade in bright but faded pastel yellow plaster, two storeys, three tall windows per storey with white stone frames and dark shutters, dark glass, tropical weathering.

**17. `fac_petropolis.jpg` — Petrópolis imperial** *(Tile = 2 storeys × 4 bays, about 9 m)*
> 19th-century Petrópolis imperial neoclassical townhouse in dusty rose-pink plaster, two storeys, four tall windows per storey with white pilasters and surrounds, dark glass, slight moss at the base.

**18. `fac_manaus.jpg` — Manaus rubber-boom** *(Tile = 2 storeys × 4 bays, about 9 m)*
> Manaus Belle Époque rubber-boom building in pale blue plaster, two storeys, four arched windows per storey with white mouldings and dark louvred shutters, heavy humid mould and water staining.

**19. `fac_palmira.jpg` — small Minas town house** *(Tile = 1 storey × 3 bays, about 5 m)*
> Simple rural Minas Gerais town house, rough whitewashed adobe wall, one storey, three wooden windows with dark-painted frames and closed shutters, a faded painted band along the base, soft worn texture.

## Anywhere — docks and industry

**20. `fac_warehouse.jpg` — brick warehouse / factory** *(Tile = 3 storeys × 4 bays, about 12 m)*
> 1920s industrial brick warehouse, dark red brick with sooty staining, three storeys, four large dark steel-framed multi-pane windows per storey under segmental brick arches, iron tie-plates between floors.

---

## Roofs

Use the same rules, but replace the first line with *"Seamless tileable texture, straight top-down view of a roof surface, filling the frame"*.

**21. `roof_terracotta.jpg` — Brazil, Lisboa, Venezia** *(Tile = about 5 m)*
> Old terracotta barrel-tile roof (telha colonial), overlapping curved clay tiles in rows, mixed orange and brown tones, lichen and dark weathering.

**22. `roof_zinc.jpg` — Paris** *(Tile = about 5 m)*
> Grey Parisian zinc roof, standing-seam metal strips running in one direction, dull blue-grey patina with white oxidation streaks.

**23. `roof_flat_plaster.jpg` — Cairo** *(Tile = about 12 m)*
> Flat dusty plaster rooftop in pale sand colour, cracks, patched repairs, faint dark water stains.

*(New York tar and London slate roofs are already in the game.)*

---

### Priority if you're short on time
1, 7, 13, 15, 21. Those five cover the most buildings across the cities we still have to build.
