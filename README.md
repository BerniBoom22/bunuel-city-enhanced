# Buñuel City: Enhanced Edition

Sandbox de mundo abierto en **Calanda (Teruel)** hecho en **Godot 4.8**, con
cartografía **real de OpenStreetMap**, físicas de vehículos y el contenido de
las versiones Classic (2D) y «La ciudad sin ley» (3D web), consistente entre
las tres.

> Cartografía © OpenStreetMap contributors, licencia ODbL 1.0 —
> https://www.openstreetmap.org/copyright (ver `ATTRIBUTION.md`).

![Logo](assets/logo.svg)

## Estado honesto: v3.1 pulido + personajes Kenney CC0

La v1 fue la base jugable; la **v2** fue el paquete de edificios, personajes
y gameplay; la **v3** añade jugabilidad móvil completa, agua/barca, fiestas,
clima/estaciones, economía/negocios y vehículos nuevos. Sigue sin ser un AAA. Lo que ya es real y lo que todavía es
estilizado:

**Real**
- Calles con nombre, red viaria, ríos (Guadalope y Guadalopillo), huerta y
  usos del suelo de Calanda desde OSM: **488 vías y 230 edificios** con huella
  real en el extracto de Calanda; **1.947 edificios en Alcañiz** y **299 en
  Andorra**. Total generado: 2.468 edificios OSM extruidos, 1.761 vías,
  634 puntos de interés, 67.000 ventanas.
- Lugares reales etiquetados si OSM los trae: Plaza de España, Iglesia de
  Nuestra Señora de la Esperanza, Centro Buñuel Calanda, Ayuntamiento, Templo
  del Pilar, Casa Museo Miguel Pellicer, Acueducto de Los Arcos, calle de la
  Virgen del Campo, nodo «LA CALANDINA», etc.
- Físicas: personaje `CharacterBody3D`, coches `VehicleBody3D` con suspensión,
  tracción, derrape y colisiones contra edificios y props; colisión del suelo
  en baldosas y de edificios como malla cóncava.
- Iluminación: cielo procedural, sol con sombras, ciclo día/noche, niebla,
  tonemap ACES, SSAO/SSR/glow según calidad, materiales PBR con texturas y
  normales procedurales, agua con shader, vegetación instanciada (3.200
  árboles) y farolas.

**Estilizado / simplificado (v1)**
- OSM apenas mapea viviendas en Calanda y Andorra, así que el casco se
  completa con **1.170 casas procedurales** junto a las calles reales. No son
  huellas OSM; se indica aquí y en los créditos del juego.
- Alcañiz (NE) y Andorra (NO) son distritos OSM reales pero a **distancia
  comprimida** (~3 km en vez de 15–18 km), unidos por carreteras de enlace.
- Personajes **Kenney Mini Characters** (CC0) con animaciones del pack y accesorios procedurales de la plantilla (opción en Pausa → Personajes Kenney para volver a los cuerpos procedurales clásicos), perros **Kenney Cube Pets** (CC0),
  tráfico cinemático por la red real y peatones por rutas simples con esquiva.
- **Novedades v2**: alturas de pueblo (2–3 plantas), tejados a dos aguas con
  alero, balcones/persianas/toldos/ropa tendida, rótulos de comercios, grafiti
  del ojo, calles con bancos/contenedores/pasos de cebra/terrazas/fuentes y
  coches aparcados, materiales PBR procedurales mejorados, emblemáticos más
  reconocibles (espadaña de la Esperanza, Ayuntamiento, Centro Buñuel,
  colegiata y castillo de Alcañiz), personajes emblemáticos distinguibles con
  gestos y perros, vehículos con variantes y faros/sirena, **9 interiores
  visitables** (iglesia, Centro Buñuel/cine, bar, casa con garaje, 3 kebabs,
  laboratorio y Museo Minero), delitos con testigos y botín (carterismo,
  atraco, vandalismo, robo de coche ocupado), trabajos y actividades (turno
  de palets, pesca, bombo, petanca, fotos, carrera de aros) y diario de
  progreso.
- **Novedades v3**:
  - **Jugabilidad móvil de verdad**: joystick virtual flotante donde pongas el
    pulgar (a fondo = correr), arrastre con el otro dedo para la cámara con
    inercia, pellizco para zoom, multitáctil real (joystick + cámara + acción
    a la vez), botón de Acción grande contextual, saltar/puñetazo/correr,
    mapa/pausa/diario/cámara, pedales y dirección en vehículo, remar/virar en
    barca, subir/bajar nadando, zonas seguras para notch, botones grandes
    escalados por DPI, vibración háptica, modo zurdo, sensibilidad/tamaño/
    inclinación para girar ajustables en Pausa → Controles móviles y
    persistidos, medidor FPS opcional, calidad Media automática en móvil y
    bajada automática si el FPS cae. En PC sin táctil el HUD se oculta (se
    puede forzar en ajustes para probar el layout).
  - **Embalse vivo** al sureste de Calanda (centro 650,1150): nadar a crol y
    bucear con aire, barca de remos «La Guadalope» con inercia y estela,
    presa transitable, embarcadero, cañaveral, patos y peces; vados de río.
  - **Fiestas**: Rompida de la Hora en la Plaza de España (tamborileros,
    cuenta atrás, toque sincronizado; celebrarla cuando quieras desde el
    cartel de fiestas o Pausa → Fiestas), Pilar con encierro de toro de
    cartón sin daño y verbena, hogueras de San Antón con patatas asadas y
    luces/árbol de Navidad en diciembre. Calendario en pausa.
  - **Clima y estaciones**: cierzo con polvo, lluvia con charcos, niebla de
    embalse al amanecer, nieve, tormenta con relámpagos; melocotoneros en
    flor en primavera y ocres en otoño según la fecha real. Modo automático
    o manual en Pausa → Clima.
  - **Economía**: garaje ampliado (600 €), segunda casa en Alcañiz (1.500 €)
    y Andorra (1.200 €), negocio de kebabs en Alcañiz con ingresos diarios
    (90/160/260 € según nivel), mercado de melocotones con precio variable
    (comprar barato, vender caro), taller para pintar (80 €) y mejorar el
    motor (300 €) del coche guardado.
  - **Vehículos nuevos**: quad de la huerta, tractor de La Calandina, camión
    de bomberos con manguera de agua jugable y autoescuela con examen por
    aros y conos.
- **Pulido v3.1** (sin contenido nuevo): mundo por chunks de 512 m con
  LOD por distancia (primitivas/frame en Plaza −80 % medido en Xvfb,
  draw calls 168→234), materiales con desgaste, luz/sombras ajustadas,
  cámara con colisión esférica e inercia, conducción con topes por
  vehículo y giro progresivo, NPC con anti-atasco y LOD de animación,
  accesorios Kenney anclados a huesos, barca amarrada al muelle,
  fiestas sin solapar, clima que arranca sorteado y no llueve en
  interiores, examen de autoescuela solo en coche y ajustes de
  accesibilidad (reducir movimiento, vibración) en Controles móviles.
- Sin verificación visual en la máquina de construcción (headless, sin GPU):
  el aspecto final hay que juzgarlo en un PC/móvil real.

## Contenido

- **Mohamed** al empezar: «Amego, ¿tienes un segarro?» (sí = a salvo; no =
  HAS MUERTO y reinicio).
- **La Calandina** junto a su nodo OSM real: Don Manolito (encargado supremo,
  gafas y dientes de ratón) frente a la puerta, con **permisos por actividad**
  y banner «Primero debes pedir permiso a Don Manolito»; la **TORBA**, el
  **laboratorio del Cristalero**, **Don Síndrome** preguntando tonterías,
  carretilleros **Don Patricio** y **Don Gitano** («¡Mañana es Halloween, mi
  día favorito del año!»), **Don Juanito** superhéroe y la **VULCAPALOTS**
  antes de la calibradora.
- **Alcañiz** con sus 3 kebabs (rollo de carne girando, comprar por 6 €) y
  **Andorra** con la **central térmica** como complejo visitable (chimenea de
  96 m, torres de refrigeración, parque de carbón).
- Casa anónima del jugador en la calle de la Virgen del Campo (dormir/guardar).
- 9 misiones históricas tranquilas y secundarias, **33 ojos de Buñuel**
  coleccionables, libertad delictiva en tono de comedia (puñetazo, robar la
  patrulla, estrellas y multa), minimapa giratorio con calles reales,
  teletransporte solo por etiquetas del mapa, pausa por secciones, música
  procedural de guitarra y guardado local.

## Controles

| Tecla | Acción |
|---|---|
| WASD / flechas | Moverse / conducir |
| Ratón | Cámara (clic en el juego para capturar; Esc libera) |
| Shift | Correr |
| Espacio | Saltar / freno de mano (derrape) |
| **E** | Acción contextual: hablar, subir/bajar del coche, máquinas, kebab… |
| F | Puñetazo |
| G | Sirena en la patrulla |
| H | Claxon |
| L | Faros (conduciendo) |
| V | Saludar |
| Tab o M | Mapa y teletransporte por etiquetas |
| J | Mostrar/ocultar objetivo |
| N | Música sí/no |
| 1 / 2 / 3 / 4 | Calidad Baja / Media / Alta / Ultra |
| Esc | Pausa |

En móvil: joystick flotante + cámara por arrastre + pellizco para zoom,
botón de Acción contextual grande y controles por modo (a pie, vehículo,
barca, nado). Ajustes en Pausa → Controles móviles.

## Calidad gráfica

Selector **Baja / Media / Alta / Ultra** (teclas 1–4, persistido): escala de
resolución 3D (0.65–1.15), MSAA, distancia de sombras (180–650 m), SSAO en
Alta+, SSR en Ultra, glow, densidad de niebla, distancia de dibujo y
vegetación. En Web el renderer es Compatibility (sin SSAO/SSR); en escritorio
Forward+.

## Cómo abrir y ejecutar

Requiere **Godot 4.8** (o 4.x reciente):

1. Abre Godot → *Import* → selecciona `project.godot` de esta carpeta.
2. Pulsa ▶ (F5). La escena principal es `scenes/main.tscn`; el mundo se
   genera en tiempo de ejecución desde `data/*.json` (unos segundos).
3. Prueba automática headless:
   `godot --headless --path . -- --smoke-test`
   (44 checks: mundo, permisos, interiores, delitos, actividades, táctil
   simulado, nado/barca, fiestas, clima, economía, quad y coche con física;
   imprime `SMOKE_OK`). Captura con HUD táctil:
   `godot --path . -- --screenshot=build/screenshot-v3-touch.png --touch-hud`

## Cómo exportar

Presets ya configurados en `export_presets.cfg`: **Web**, **Linux** y
**Windows Desktop**.

1. En Godot: *Editor → Manage Export Templates → Download and Install*
   (plantillas oficiales de tu versión).
2. *Project → Export…* → elige preset → *Export Project*.
   - Web → `build/web/index.html` (sírvelo por HTTP; GitHub Pages vale).
   - Linux → `build/linux/BunuelCityEnhanced.x86_64`
   - Windows → `build/windows/BunuelCityEnhanced.exe`
3. Por línea de comandos:
   `godot --headless --path . --export-release "Web" build/web/index.html`

## Datos OSM

`tools/osm_to_world.py` reproduce la descarga y el procesado (Overpass para
Calanda; API 0.6 de OSM para Alcañiz/Andorra) y regenera `data/*.json` con
coordenadas en metros locales. Atribución ODbL en `ATTRIBUTION.md`, en el HUD
y en los créditos del juego.

## Arquitectura

```
scenes/main.tscn        Escena principal mínima
scripts/main.gd         Orquestación: HUD, diálogos, misiones, policía, pausa/mapa, calidades, guardado
scripts/world_builder.gd  OSM -> mallas fusionadas, colisiones, vegetación, farolas, etiquetas
scripts/content_builder.gd La Calandina, kebabs, térmica, casa, ojos, carretillas
scripts/player.gd       Tercera persona + cámara orbital con colisión
scripts/vehicle.gd      VehicleBody3D (suspensión, derrape, sirena)
scripts/npc.gd          Peatones y personajes con nombre
scripts/character_factory.gd Personajes low-poly articulados
scripts/materials.gd    PBR procedural (texturas/normales por código) + shader de agua
scripts/minimap.gd      Minimapa/mapa con calles reales
scripts/touch_controls.gd HUD táctil: joystick flotante, cámara, pedales, ajustes
scripts/v3_world.gd     Embalse/barca/nado, fiestas, clima y estaciones
scripts/v3_economy.gd   Economía/negocios, mercado, taller, autoescuela, manguera
data/*.json             Extractos OSM procesados (ODbL)
tools/osm_to_world.py   Descarga/procesado reproducible de OSM
assets/logo.svg         Logo original de Buñuel City
```

## Roadmap hacia la «definitiva»

2. **Cartografía**: huellas de vivienda reales completas (Catastro INSPIRE
   como complemento a OSM), alturas por planta, tejados a dos aguas desde la
   huella, relieve del terreno (MDT) con el Monte Calvario y el embalse.
2. **Gráficos**: texturas fotográficas/PBR por tipo de fachada, decals de
   desgaste, reflejos planares en agua, nubes volumétricas, oclusión por
   distancia (LOD por chunks con streaming).
3. **Vida**: rutinas vecinales por hora, tráfico con semáforos y cruces.
4. **Gameplay**: interiores completos, camión frigorífico conducible,
   autobús Calanda–Alcañiz, segundo coche en el garaje ampliado.
5. **Distritos**: carretera real completa a Alcañiz/Andorra con streaming.
6. **Plataformas**: mando/gamepad completo, build Android nativa.
