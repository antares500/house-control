// Una cámara de seguridad en la pared: un soporte, una cabeza que gira y mira hacia abajo a la habitación, una
// luz de estado, y —mientras su hoja está abierta— el cono de lo que ve. Una cámara en modo
// privado esconde su lente hacia abajo, como hacen muchas cámaras de interior.
import * as THREE from 'three';
import { box, cyl, mat, at } from './kit.js';

const WALL_ROT = { north: 0, south: Math.PI, west: Math.PI / 2, east: -Math.PI / 2 };
const rad = THREE.MathUtils.degToRad;
const LED = { rec: new THREE.Color('#ff4157'), live: new THREE.Color('#4fa8ff'), off: new THREE.Color('#000000') };
const CONE_REACH = 3.2;

export class CameraUnit {
  constructor(cfg) {
    this.cfg = cfg;
    this.id = cfg.id;

    this.group = new THREE.Group();
    this.group.position.set(cfg.pos[0], cfg.y, cfg.pos[1]);
    this.group.rotation.y = WALL_ROT[cfg.wall];

    const white = mat('#eef0f3', { rough: 0.32 });
    const dark = mat('#14161b', { rough: 0.5 });
    // El soporte: una placa en la pared y un brazo hasta la cabeza.
    const bracket = new THREE.Group();
    bracket.position.z = 0.1; // la cara interior de la pared
    bracket.add(
      at(box(0.09, 0.12, 0.016, white, { r: 0.006 }), 0, -0.06, 0.008),
      at(box(0.03, 0.03, 0.1, white, { r: 0.008 }), 0, -0.015, 0.06),
    );
    this.group.add(bracket);

    // La cabeza gira (guiñada) en el brazo y se inclina (cabeceo) dentro de él.
    this.yaw = new THREE.Group();
    this.yaw.position.set(0, 0, 0.1 + 0.11);
    this.pitch = new THREE.Group();
    this.yaw.add(this.pitch);
    const shell = box(0.1, 0.085, 0.15, white, { r: 0.03 });
    shell.position.set(0, -0.0425, 0);
    const hood = box(0.11, 0.014, 0.07, white, { r: 0.006 });
    hood.position.set(0, 0.035, 0.045);
    const bezel = cyl(0.033, 0.033, 0.012, dark, 32);
    bezel.rotation.x = Math.PI / 2;
    bezel.position.set(0, 0, 0.075);
    this.glass = new THREE.MeshStandardMaterial({ color: '#0b1020', roughness: 0.08, metalness: 0.6, emissive: '#0d2a5c', emissiveIntensity: 0.4 });
    const lens = cyl(0.019, 0.019, 0.006, this.glass, 28);
    lens.rotation.x = Math.PI / 2;
    lens.position.set(0, 0, 0.082);
    this.led = new THREE.MeshStandardMaterial({ color: '#202228', emissive: '#000000', roughness: 0.4 });
    const led = new THREE.Mesh(new THREE.SphereGeometry(0.006, 12, 8), this.led);
    led.position.set(0.034, 0.024, 0.076);
    this.pitch.add(shell, hood, bezel, lens, led);
    this.yaw.add(at(box(0.034, 0.03, 0.034, white, { r: 0.01 }), 0, 0.02, -0.06));
    this.group.add(this.yaw);
    this.group.traverse((o) => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });

    // El cono de lo que ve, mostrado mientras es la cámara mirada.
    this.cone = buildCone(cfg.fov, 16 / 9);
    this.cone.visible = false;
    this.pitch.add(this.cone);

    this.hit = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.36, 0.5), new THREE.MeshBasicMaterial());
    this.hit.position.set(0, -0.04, 0.3);
    this.hit.visible = false;
    this.hit.userData = { kind: 'camera', id: cfg.id };
    this.group.add(this.hit);

    this.aim = { yaw: 0, pitch: 0 };
    this.goal = { yaw: 0, pitch: 0 };
    this.ledColor = LED.off.clone();
    this.ledGoal = LED.off.clone();
    this.blink = 0;
    this.hover = 0;
    this.hoverGoal = 0;
    this.coneLevel = 0;
    this.coneGoal = 0;
    this.recording = false;
  }

  anchor(out) {
    return out.set(0, 0.08, 0.25).applyMatrix4(this.group.matrixWorld);
  }

  apply(state, { instant = false } = {}) {
    const cfg = this.cfg;
    // Privacidad: la lente gira hacia abajo y lejos, fuera de la vista de la habitación.
    this.goal.yaw = state.on ? rad(cfg.aim + (state.pan || 0)) : 0;
    this.goal.pitch = state.on ? rad(cfg.tilt + (state.tiltBy || 0)) : rad(82);
    this.recording = state.on && state.record;
    this.ledGoal.copy(!state.on || !state.led || state.online === false ? LED.off : state.record ? LED.rec : LED.live);
    if (instant) { this.aim.yaw = this.goal.yaw; this.aim.pitch = this.goal.pitch; this.ledColor.copy(this.ledGoal); }
  }

  /** Muestra (u oculta) el cono de lo que ve. */
  showCone(on) { this.coneGoal = on ? 1 : 0; }

  update(dt) {
    const k = 1 - Math.exp(-dt * 5);
    this.aim.yaw += (this.goal.yaw - this.aim.yaw) * k;
    this.aim.pitch += (this.goal.pitch - this.aim.pitch) * k;
    this.yaw.rotation.y = this.aim.yaw;
    this.pitch.rotation.x = this.aim.pitch;
    this.ledColor.lerp(this.ledGoal, 1 - Math.exp(-dt * 8));
    this.blink += dt;
    // La luz de una cámara que graba respira; una en directo se queda encendida.
    const pulse = this.recording ? 0.55 + 0.45 * Math.sin(this.blink * 3.2) : 1;
    this.led.emissive.copy(this.ledColor);
    this.led.emissiveIntensity = 3 * pulse;
    this.hover += (this.hoverGoal - this.hover) * (1 - Math.exp(-dt * 14));
    this.yaw.scale.setScalar(1 + this.hover * 0.12);
    this.coneLevel += (this.coneGoal - this.coneLevel) * (1 - Math.exp(-dt * 6));
    this.cone.visible = this.coneLevel > 0.01;
    if (this.cone.visible) {
      this.cone.userData.fill.opacity = 0.09 * this.coneLevel;
      this.cone.userData.edges.opacity = 0.5 * this.coneLevel;
    }
    const moving = Math.abs(this.goal.yaw - this.aim.yaw) + Math.abs(this.goal.pitch - this.aim.pitch) > 0.001
      || Math.abs(this.hoverGoal - this.hover) > 0.004 || Math.abs(this.coneGoal - this.coneLevel) > 0.004;
    // La luz que respira mantiene animándose una cámara que graba, pero solo mientras se la mira.
    return moving || (this.recording && this.coneLevel > 0.5);
  }

  /** Pone `out` donde está la lente y mirando donde ella mira. */
  lens(out) {
    this.group.updateWorldMatrix(true, true);
    out.position.set(0, 0, 0.09).applyMatrix4(this.pitch.matrixWorld);
    const ahead = new THREE.Vector3(0, 0, 1).applyMatrix4(this.pitch.matrixWorld);
    out.up.set(0, 1, 0);
    out.lookAt(ahead);
    return out;
  }
}

// Una pirámide desde la lente, su extremo lejano un rectángulo con la proporción de la cámara.
function buildCone(fov, aspect) {
  // `fov` es el ángulo horizontal de visión.
  const w = Math.tan(rad(fov / 2)) * CONE_REACH;
  const h = w / aspect;
  const tip = [0, 0, 0.08];
  const far = [[-w, h], [w, h], [w, -h], [-w, -h]].map(([x, y]) => [x, y, CONE_REACH]);
  const tris = [];
  for (let i = 0; i < 4; i++) tris.push(...tip, ...far[i], ...far[(i + 1) % 4]);
  const fillGeo = new THREE.BufferGeometry();
  fillGeo.setAttribute('position', new THREE.Float32BufferAttribute(tris, 3));
  const fill = new THREE.MeshBasicMaterial({ color: '#7cc4ff', transparent: true, opacity: 0, depthWrite: false, side: THREE.DoubleSide, toneMapped: false });
  const lines = [];
  for (let i = 0; i < 4; i++) lines.push(...tip, ...far[i], ...far[i], ...far[(i + 1) % 4]);
  const edgeGeo = new THREE.BufferGeometry();
  edgeGeo.setAttribute('position', new THREE.Float32BufferAttribute(lines, 3));
  const edges = new THREE.LineBasicMaterial({ color: '#9fd4ff', transparent: true, opacity: 0, depthWrite: false, toneMapped: false });
  const group = new THREE.Group();
  group.add(new THREE.Mesh(fillGeo, fill), new THREE.LineSegments(edgeGeo, edges));
  group.userData = { fill, edges };
  group.traverse((o) => { o.castShadow = false; o.receiveShadow = false; o.raycast = () => {}; });
  return group;
}

/** El ángulo vertical de visión que quiere three.js, para uno horizontal y una proporción. */
export const verticalFov = (fov, aspect) => THREE.MathUtils.radToDeg(2 * Math.atan(Math.tan(rad(fov / 2)) / aspect));
