import {
  createElement, Power, Sun, Sofa, Film, Moon, DoorOpen, LampCeiling, LampFloor, LampDesk, Lightbulb,
  Snowflake, Flame, Droplets, Fan, Wind, Leaf, ChevronDown, ChevronLeft, Plus, Minus, Thermometer,
  SlidersHorizontal, Check, House, Settings2, AirVent, Sparkles, FolderOpen, Plug, Lamp, SunDim, SunMedium,
  Tv, BedDouble, Palette, RefreshCw, X,
  ShieldCheck, Link2, Copy, MessageSquareText, BookOpen, Terminal, RotateCcw, Globe, Laptop, Clock, Box, Download,
  Undo2, Activity, KeyRound, ArrowUpRight, Camera, Square,
  HouseWifi, Smartphone, Radar, CircleCheck, CircleAlert, ChevronRight, Unlink, LoaderCircle, Router,
  List, Trash2, Scan, Redo2, Map as MapIcon, DoorClosed, Armchair,
  EyeOff, WifiOff, Maximize2, Aperture, ChevronUp, PersonStanding, CircleDot, FlipVertical2, Cctv,
  Layers, Waypoints, Timer, ChevronsUp, RotateCw, ZoomIn, ZoomOut, SquareSplitHorizontal, CopyPlus, AppWindow, SquareDashed,
  TreePine, Sparkle, Waves, Gift, Star, Play, Pause, Locate, BatteryCharging, BatteryFull, BatteryMedium, BatteryLow, BatteryWarning,
  HousePlug, Droplet, Pencil,
  Volume2, VolumeX, Volume1, ArrowLeft, Menu, Rewind, FastForward, SkipBack, SkipForward, Keyboard, Info, HdmiPort, LayoutGrid,
} from 'lucide';

// Formas que lucide no tiene, dibujadas en su rejilla de 24 píxeles y en su estilo.
// Una guirnalda de lucecitas: un cable que se comba con bombillas colgando.
const Garland = [
  ['path', { d: 'M2 5c3 4 7 4 10 0s7-4 10 0' }],
  ['path', { d: 'M5 7.6v2.4' }], ['circle', { cx: 5, cy: 12.2, r: 2 }],
  ['path', { d: 'M12 5v4' }], ['circle', { cx: 12, cy: 11.2, r: 2 }],
  ['path', { d: 'M19 7.6v2.4' }], ['circle', { cx: 19, cy: 12.2, r: 2 }],
  ['path', { d: 'M8.5 17.5h7' }],
];
// Un robot aspirador visto desde arriba: el cuerpo, su torreta láser y el parachoques delantero.
// Niebla: una nube baja sobre líneas de bruma.
const Fog = [
  ['path', { d: 'M7 15a4 4 0 1 1 .6-7.96A5.5 5.5 0 0 1 18.3 9 3.5 3.5 0 0 1 17.5 15' }],
  ['path', { d: 'M4 18h13' }], ['path', { d: 'M7 21h13' }],
];
// Un farolillo: cuerpo ovalado con su borla.
const Lantern = [
  ['path', { d: 'M9 3h6' }], ['path', { d: 'M12 3v2' }],
  ['ellipse', { cx: 12, cy: 11, rx: 6, ry: 6 }],
  ['path', { d: 'M12 5v12' }], ['path', { d: 'M6.5 8.5h11' }], ['path', { d: 'M6.5 13.5h11' }],
  ['path', { d: 'M10 20h4' }], ['path', { d: 'M12 17v3' }],
];
// Una máscara de carnaval.
const Mask = [
  ['path', { d: 'M3 9c3-2 6-2 9 1 3-3 6-3 9-1-1 5-4 8-9 8S4 14 3 9Z' }],
  ['circle', { cx: 8, cy: 11, r: 1.1 }], ['circle', { cx: 16, cy: 11, r: 1.1 }],
];
// Un arcoíris.
const Rainbow = [
  ['path', { d: 'M3 18a9 9 0 0 1 18 0' }],
  ['path', { d: 'M6.5 18a5.5 5.5 0 0 1 11 0' }],
  ['path', { d: 'M10 18a2 2 0 0 1 4 0' }],
];
// Un lazo.
const Ribbon = [
  ['path', { d: 'M12 10 6 4a3 3 0 1 0 4 5l2 1 2-1a3 3 0 1 0 4-5l-6 6Z' }],
  ['path', { d: 'm10 12-2 8 3-2 1 2 1-2 3 2-2-8' }],
];
// Una caldera mural: cuerpo vertical, mirilla con llama y tubos por abajo.
const Boiler = [
  ['rect', { x: 6, y: 2.5, width: 12, height: 15, rx: 2.5 }],
  ['circle', { cx: 12, cy: 9, r: 3 }],
  ['path', { d: 'M12 6.8c.9 1 .9 2.2 0 3.4-.9-1.2-.9-2.4 0-3.4Z' }],
  ['path', { d: 'M8.5 20.5v-3M12 20.5v-3M15.5 20.5v-3' }],
];
const Vacuum = [
  ['circle', { cx: 12, cy: 12, r: 9 }],
  ['circle', { cx: 12, cy: 9.5, r: 2.6 }],
  ['path', { d: 'M7 17.2a7 7 0 0 0 10 0' }],
];

const ICONS = {
  power: Power, sun: Sun, sofa: Sofa, film: Film, moon: Moon, door: DoorOpen,
  ceiling: LampCeiling, pendant: Lamp, spots: Lightbulb, floor: LampFloor, table: LampDesk, strip: Sparkles,
  cool: Snowflake, heat: Flame, dry: Droplets, fan: Fan, auto: RefreshCw, wind: Wind, leaf: Leaf,
  down: ChevronDown, back: ChevronLeft, plus: Plus, minus: Minus, thermo: Thermometer,
  sliders: SlidersHorizontal, check: Check, home: House, settings: Settings2, ac: AirVent,
  folder: FolderOpen, plug: Plug, dim: SunDim, bright: SunMedium, tv: Tv, bed: BedDouble,
  palette: Palette, sparkles: Sparkles, close: X,
  shield: ShieldCheck, link: Link2, copy: Copy, chat: MessageSquareText, book: BookOpen, terminal: Terminal,
  rotate: RotateCcw, globe: Globe, laptop: Laptop, clock: Clock, box: Box, download: Download, undo: Undo2,
  activity: Activity, key: KeyRound, external: ArrowUpRight, camera: Camera, stop: Square,
  homeassistant: HouseWifi, phone: Smartphone, radar: Radar, ok: CircleCheck, alert: CircleAlert,
  next: ChevronRight, unlink: Unlink, spinner: LoaderCircle, bridge: Router, bulb: Lightbulb,
  list: List, trash: Trash2, fit: Scan, redo: Redo2, map: MapIcon, opening: DoorClosed, furniture: Armchair,
  timer: Timer, layers: Layers, stairs: ChevronsUp, rotateCw: RotateCw, zoomIn: ZoomIn, zoomOut: ZoomOut,
  eyeOff: EyeOff, wifiOff: WifiOff, expand: Maximize2, aperture: Aperture, up: ChevronUp,
  motion: PersonStanding, record: CircleDot, flip: FlipVertical2, cctv: Cctv,
  homebridge: Waypoints, split: SquareSplitHorizontal, duplicate: CopyPlus, window: AppWindow, room: SquareDashed,
  tree: TreePine, garland: Garland, fog: Fog, lantern: Lantern, mask: Mask, rainbow: Rainbow, ribbon: Ribbon, sparkle: Sparkle, waves: Waves, gift: Gift, star: Star, snowflake: Snowflake,
  vacuum: Vacuum, boiler: Boiler, play: Play, pause: Pause, locate: Locate, dock: HousePlug, droplet: Droplet, edit: Pencil,
  volume: Volume2, volumeLow: Volume1, mute: VolumeX, arrowBack: ArrowLeft, menu: Menu, rewind: Rewind, forward: FastForward,
  previous: SkipBack, skip: SkipForward, keyboard: Keyboard, info: Info, input: HdmiPort, apps: LayoutGrid,
  batteryCharging: BatteryCharging, batteryFull: BatteryFull, batteryMedium: BatteryMedium, batteryLow: BatteryLow, batteryWarning: BatteryWarning,
};

export function icon(name, size = 18, stroke = 1.8) {
  const el = createElement(ICONS[name] || ICONS.sparkles);
  el.setAttribute('width', size);
  el.setAttribute('height', size);
  el.setAttribute('stroke-width', stroke);
  el.classList.add('icon');
  return el;
}
