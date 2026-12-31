// Caldera mural (4HEAT y similares) en el plano, como un aire acondicionado
// pero con diseño propio: cuerpo vertical, mirilla con llama, pantalla y
// tubos por abajo. Es un primer diseño de la casa, pensado para que la
// persona lo ajuste a su caldera real más adelante; no copia el aspecto de
// ninguna marca.
import * as THREE from 'three';
import { box, cyl, mat, at } from './kit.js';

export const BOILER_COLOR = '#ff8c3a';
const WALL_ROT = { north: 0, south: Math.PI, west: Math.PI / 2, east: -Math.PI / 2 };

export class BoilerUnit {
  constructor(cfg) {
    this.cfg = cfg;
    this.id = cfg.id;

    this.group = new THREE.Group();
    // `y` es el centro del cuerpo: una caldera mural cuelga a media altura,
    // no bajo el techo como un aire acondicionado.
    this.group.position.set(cfg.pos[0], cfg.y, cfg.pos[1]);
    this.group.rotation.y = WALL_ROT[cfg.wall];

    const body = new THREE.Group();
    body.position.z = 0.1 + 0.16; // apoyada en la cara interior de la pared
    const shell = mat('#eef0f2', { rough: 0.4 });
    const dark = mat('#2a2e35', { rough: 0.55 });
    const metal = mat('#9aa3b5', { rough: 0.35, metal: 0.7 });
    // La mirilla y la pantalla se encienden con la llama; sus materiales son
    // propios de esta unidad, no de la caché compartida de kit.js.
    this.flame = new THREE.MeshStandardMaterial({ color: '#1c140d', emissive: '#000000', roughness: 0.4 });
    this.display = new THREE.MeshStandardMaterial({ color: '#14181f', emissive: '#000000', roughness: 0.35 });
    this.led = new THREE.MeshStandardMaterial({ color: '#30343c', emissive: '#000000', roughness: 0.4 });

    body.add(
      // Cuerpo vertical redondeado, más alto que ancho: se lee «caldera» y
      // no «aire» de un vistazo.
      at(box(0.44, 0.78, 0.32, shell, { r: 0.06 }), 0, -0.39, 0),
      // Franja superior de ventilación y tapa inferior de servicio.
      at(box(0.38, 0.05, 0.02, dark, { r: 0.008 }), 0, 0.3, 0.155),
      at(box(0.4, 0.1, 0.02, mat('#dde1e6', { rough: 0.45 }), { r: 0.01 }), 0, -0.36, 0.155),
      // Mirilla redonda con la llama dentro.
      at(cyl(0.085, 0.085, 0.02, dark, 32), 0, -0.02, 0.15),
      at(cyl(0.062, 0.062, 0.024, this.flame, 32), 0, -0.02, 0.15),
      // Pantalla de consigna y piloto de estado.
      at(box(0.16, 0.07, 0.012, this.display, { r: 0.006 }), -0.07, -0.3, 0.165),
      at(box(0.03, 0.03, 0.012, this.led, { r: 0.006 }), 0.12, -0.3, 0.165),
      // Tubos de ida, retorno y gas saliendo por abajo hacia la pared.
      at(cyl(0.021, 0.021, 0.34, metal, 16), -0.13, -0.73, -0.05),
      at(cyl(0.021, 0.021, 0.34, metal, 16), -0.04, -0.73, -0.05),
      at(cyl(0.016, 0.016, 0.3, mat('#c9a24a', { rough: 0.4, metal: 0.6 }), 16), 0.06, -0.69, -0.05),
      at(cyl(0.026, 0.026, 0.3, mat('#e8e8e8', { rough: 0.6 }), 16), 0.15, -0.69, -0.05),
      // Chimenea corta por arriba, pegada a la pared.
      at(cyl(0.05, 0.05, 0.3, metal, 20), 0, 0.39, -0.06),
    );
    // Los cilindros de kit.js nacen apoyados en y=0 y mirando a +y: la
    // mirilla tiene que mirar a la habitación (+z).
    for (const mesh of body.children.slice(3, 5)) {
      mesh.rotation.x = Math.PI / 2;
      mesh.position.y += 0.02;
    }
    body.traverse((o) => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });
    this.group.add(body);
    this.body = body;

    // Resplandor cálido en la pared y el suelo mientras quema, como el baño
    // de color de un aire en modo calor.
    this.wash = new THREE.PointLight(0xff8c3a, 0, 3.2, 2);
    this.wash.position.set(0, -0.2, 0.8);
    this.group.add(this.wash);

    this.hit = new THREE.Mesh(new THREE.BoxGeometry(0.8, 1.2, 0.7), new THREE.MeshBasicMaterial());
    this.hit.position.set(0, -0.1, 0.3);
    this.hit.visible = false;
    this.hit.userData = { kind: 'boiler', id: cfg.id };
    this.group.add(this.hit);

    this.power = 0;
    this.goal = 0;
    this.alarm = false;
    this.clock = 0;
    this.hover = 0;
    this.hoverGoal = 0;
    this.animating = false;
  }

  anchor(out) {
    return out.set(0, 0.45, 0.25).applyMatrix4(this.group.matrixWorld);
  }

  apply(state, { instant = false } = {}) {
    this.goal = state?.on ? 1 : 0;
    this.alarm = state?.alarm === true;
    if (instant) this.power = this.goal;
  }

  update(dt) {
    this.power += (this.goal - this.power) * (1 - Math.exp(-dt * 3));
    if (Math.abs(this.goal - this.power) < 0.002) this.power = this.goal;
    this.hover += (this.hoverGoal - this.hover) * (1 - Math.exp(-dt * 14));
    this.clock += dt;

    // La llama tiembla un poco; una alarma tiñe el piloto de rojo aunque la
    // caldera esté apagada, para que se vea sin abrir su hoja.
    const flicker = 0.85 + Math.sin(this.clock * 11) * 0.08 + Math.sin(this.clock * 23 + 1.7) * 0.07;
    this.flame.emissive.set('#ff7a26');
    this.flame.emissiveIntensity = this.power * 2.6 * flicker;
    this.display.emissive.set('#ffb056');
    this.display.emissiveIntensity = this.power * 0.9;
    this.led.emissive.set(this.alarm ? '#ff3b4a' : '#ff8c3a');
    this.led.emissiveIntensity = this.alarm ? 2.4 : this.power * 2.4;
    this.wash.intensity = this.power * 1.1 * flicker;
    this.body.scale.setScalar(1 + this.hover * 0.05);

    this.animating = this.power > 0.004;
    return this.animating || Math.abs(this.hoverGoal - this.hover) > 0.004 || this.goal !== this.power;
  }
}
