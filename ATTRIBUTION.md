# Atribución y licencias

## Cartografía

Los datos de `data/calanda.json`, `data/alcaniz.json` y `data/andorra.json`
proceden de **OpenStreetMap**:

> © OpenStreetMap contributors — licencia **ODbL 1.0**
> https://www.openstreetmap.org/copyright

Descargados el 2026-12-16 desde Overpass API (Calanda) y desde la API 0.6 de
OpenStreetMap (Alcañiz y Andorra), y procesados con `tools/osm_to_world.py`
(conversión a metros locales). La atribución también aparece en el HUD, en la
pantalla inicial y en la pausa del juego.

## Motor y assets

- Motor: [Godot Engine](https://godotengine.org) 4.8 (licencia MIT).
- Personajes: **Mini Characters** y **Cube Pets** de [Kenney](https://kenney.nl)
  (https://kenney.nl/assets/mini-characters y https://kenney.nl/assets/cube-pets),
  licencia **Creative Commons Zero (CC0)**. Descargados de la web oficial de
  Kenney el 2026-12-17 por la vía gratuita sin donación; licencia incluida en
  `assets/kenney/mini-characters/LICENSE.txt` y
  `assets/kenney/cube-pets/LICENSE.txt`. Los GLB se recortaron a las
  animaciones usadas en el juego para reducir el peso web. Crédito a Kenney
  aunque CC0 no lo exige.
- Resto de modelos, materiales, texturas, música y logo: originales,
  generados por código dentro de este proyecto.
- Juego original sin IP ni assets de ninguna saga comercial. Los personajes y
  locales de ficción (La Calandina y su plantilla, los kebabs, etc.) conviven
  con la cartografía real; la casa del jugador es anónima.
