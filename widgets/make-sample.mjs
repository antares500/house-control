// Escribe Resources/sample-home.json: el piso de demostración en su ambiente «Cozy», que los
// widgets muestran hasta que la app ha escrito la casa real (la galería de widgets, una instalación nueva).
//   node widgets/make-sample.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

globalThis.window = globalThis;
globalThis.location = { search: '' };
globalThis.localStorage = { getItem: () => null, setItem() {} };

const web = fileURLToPath(new URL('../web/', import.meta.url));
const { normalize } = await import(`${web}src/config.js`);
const { createStore } = await import(`${web}src/store.js`);
const { widgetSnapshot } = await import(`${web}src/widgets.js`);

const config = normalize(JSON.parse(readFileSync(`${web}public/plans/home.json`, 'utf8')));
const store = createStore(config);
store.applyScene('cozy');
store.setAC(config.acs[0].id, { on: true, target: 23 });
for (const ac of Object.values(store.state.acs)) ac.roomTemp = 25.4;
const snapshot = { ...widgetSnapshot(config, store, 'home'), updated: 0 };
writeFileSync(new URL('Resources/sample-home.json', import.meta.url), `${JSON.stringify(snapshot)}\n`);
process.exit(0); // el temporizador de simulación del almacén mantendría node en marcha
