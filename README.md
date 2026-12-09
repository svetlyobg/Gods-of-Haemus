# Богове на Хемус / Gods of Haemus

![License](https://img.shields.io/github/license/svetlyobg/Gods-of-Haemus)
![GitHub repo size](https://img.shields.io/github/repo-size/svetlyobg/Gods-of-Haemus)
![GitHub top language](https://img.shields.io/github/languages/top/svetlyobg/Gods-of-Haemus)
![GitHub language count](https://img.shields.io/github/languages/count/svetlyobg/Gods-of-Haemus)
![GitHub pull requests](https://img.shields.io/github/issues-pr/svetlyobg/Gods-of-Haemus)
![GitHub issues](https://img.shields.io/github/issues/svetlyobg/Gods-of-Haemus)
![Twitter Follow](https://img.shields.io/twitter/follow/svkosev?style=social)
[![LinkedIn](https://img.shields.io/badge/LinkedIn-0A66C2)](https://www.linkedin.com/in/svetlozar-kosev-m-sc-it-278058144/)

[Български](#български) · [English](#english)

![Сив прототип в Godot / Greybox prototype in Godot](docs/screenshot.png)

| Пелтаст / Peltast | Конник / Horseman | Орфически певец / Orphic singer |
|---|---|---|
| ![Peltast](art/units/thracians/renders/peltast_front34.png) | ![Horseman](art/units/thracians/renders/horseman_front34.png) | ![Singer](art/units/thracians/renders/singer_front34.png) |

---

## Български

Стратегия в реално време (RTS) по тракийската, прабългарската и славянската история и по българския фолклор. Моделите са low poly и се правят в Blender, а играта е на Godot 4.

### Какво има досега

- **Дизайн документ:** [`docs/ideas.md`](docs/ideas.md). В него са цивилизациите (траки, прабългари, славяни, Византия), боговете, фолклорните същества, божествените сили и обхватът на играта.
- **Три тракийски единици** в [`art/units/thracians`](art/units/thracians): пелтаст, конник и орфически певец. Всяка има `.blend`, `.glb` и рендери. Всеки модел е около 1000–1450 триъгълника и е без скелет.
- **Сив прототип в Godot** в [`game/`](game):
  - две тракийски селища на една карта;
  - работници, които събират дърво и злато и строят склад, казарма, светилище, палисада с порта и стрелкови кули;
  - обучение на единици от сградите, с опашка и сборен пункт;
  - избиране с клик или правоъгълник, движение в строй и атака;
  - пелтастите хвърлят дротици, конниците бият отблизо, а певците лекуват;
  - вражески AI, който също събира, строи и напада на вълни след 20-тата минута, с обратно броене и известия;
  - Губи този, чието Селище бъде разрушено.
- **Снимки за вдъхновение** в [`reference/images`](reference/images): Перперикон, Родопите, Татул, Мадара, Плиска, славянски и прабългарски богове.

Работникът и сградите засега са сиви фигури. Анимации и истинско търсене на път още няма.

### Изисквания

- [Godot 4.4](https://godotengine.org/) или по-нов, версията Standard (не .NET).
- [Blender](https://www.blender.org/) 4.x или 5.x, ако искаш да променяш моделите.

### Как се пуска

1. В Godot Project Manager натисни **Import** и избери `game/project.godot`.
2. Натисни **F5**.

### Управление

| Действие | Как |
|---|---|
| Избор | ляв клик или влачене. Shift добавя към избраните |
| Цялата армия (без работниците) | Ctrl+A |
| Следващ свободен работник | `.` (точка) |
| Събиране | десен клик с работници по дърво или златна жила |
| Строене | избери работник, натисни бутон долу и постави сградата с ляв клик |
| Обучение | избери сграда и натисни бутона за единицата долу |
| Сборен пункт | избери сграда и цъкни с десен бутон |
| Движение | десен клик по земята |
| Атака | десен клик по враг |
| Певецът да следва воин | десен клик на свой воин |
| Камера | WASD, стрелките или мишката до края на екрана. Q/E въртят, колелцето приближава |
| Камера към избраните | Space |
| Откажи избора | Esc |
| Нова игра | R (след края на битката) |

Подробности има в [`game/README.md`](game/README.md).

### Бележки

- Моделите в `game/assets/units/` са копия на `.glb` файловете от `art/units/thracians/`. Когато промениш модел в Blender, експортирай го и там.
- Снимките в `reference/images` са събрани от интернет за вдъхновение. Авторските права върху тях са на авторите им и MIT лицензът не важи за тях.

### Лиценз

[MIT](LICENSE). Не важи за снимките в `reference/images`.

---

## English

A real-time strategy (RTS) game based on Thracian, Proto-Bulgarian and Slavic history and Bulgarian folklore. The models are low poly and made in Blender. The game is built in Godot 4.

### What is here so far

- **Design document:** [`docs/ideas.md`](docs/ideas.md), in Bulgarian. It covers the civilizations (Thracians, Proto-Bulgarians, Slavs, Byzantium), the gods, the folklore creatures, the divine powers and the game's scope.
- **Three Thracian units** in [`art/units/thracians`](art/units/thracians): a peltast, a horseman and an Orphic singer. Each one has a `.blend` file, a `.glb` file and renders. Each model is about 1,000–1,450 triangles and has no rig.
- **Greybox prototype in Godot** in [`game/`](game):
  - two Thracian settlements on one map;
  - workers who gather wood and gold and build a storehouse, barracks, shrine, palisade with a gate and archer towers;
  - unit training in buildings, with a queue and a rally point;
  - click or box selection, formation moves and attacks;
  - peltasts throw javelins, horsemen fight in melee and singers heal;
  - an enemy AI that also gathers, builds and attacks in waves after the 20th minute, with a countdown and alerts;
  - The side whose Settlement is destroyed loses.
- **Reference photos** in [`reference/images`](reference/images): Perperikon, the Rhodopes, Tatul, Madara, Pliska, and Slavic and Proto-Bulgarian gods.

The worker and the buildings are still grey placeholder shapes. There are no animations or real pathfinding yet.

### Requirements

- [Godot 4.4](https://godotengine.org/) or newer, the Standard version (not .NET).
- [Blender](https://www.blender.org/) 4.x or 5.x, if you want to edit the models.

### How to run

1. In the Godot Project Manager, click **Import** and choose `game/project.godot`.
2. Press **F5**.

### Controls

| Action | How |
|---|---|
| Select | Left-click or drag. Shift adds to the selection |
| Whole army (no workers) | Ctrl+A |
| Next idle worker | `.` (period) |
| Gather | Right-click a tree or gold vein with workers selected |
| Build | Select a worker, press a button at the bottom and place the building with a left-click |
| Train | Select a building and press the unit's button at the bottom |
| Rally point | Select a building and right-click |
| Move | Right-click the ground |
| Attack | Right-click an enemy |
| Singer follows a warrior | Right-click one of your warriors |
| Camera | WASD, arrow keys or the mouse at the screen edge. Q/E rotate and the wheel zooms |
| Camera to selection | Space |
| Clear selection | Esc |
| New game | R (after the battle ends) |

The in-game text is in Bulgarian. For details, see [`game/README.md`](game/README.md), which is also in Bulgarian.

### Notes

- The models in `game/assets/units/` are copies of the `.glb` files in `art/units/thracians/`. When you change a model in Blender, export it there too.
- The photos in `reference/images` were collected from the internet for inspiration. Their copyright belongs to their authors, and the MIT licence does not cover them.

### License

[MIT](LICENSE). It does not cover the photos in `reference/images`.
