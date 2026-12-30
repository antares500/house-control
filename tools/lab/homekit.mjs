// Una casa HomeKit de mentira para probar el soporte de Apple Home de House Control sin hardware:
// un bridge con lámparas regulables, de blanco ajustable y de color, un enchufe, dos aires acondicionados
// («heater coolers» de HomeKit) y un sensor de temperatura. Añádela en la app Casa — o en el
// simulador de iOS — como un accesorio real, con el código de configuración que imprime.
//
//   cd tools/lab && npm install && npm run homekit
//
// Cada cambio que hace una app se imprime, y la lectura del sensor deriva, para observar ambas
// direcciones. El estado se guarda en tools/lab/.homekit (bórralo para desemparejar y empezar de nuevo).
import { Accessory, Bridge, Categories, Characteristic, HAPStorage, MDNSAdvertiser, Service, uuid } from 'hap-nodejs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
HAPStorage.setCustomStoragePath(path.join(here, '.homekit'));

const PIN = process.env.PIN || '031-45-154';
const PORT = Number(process.env.PORT || 51826);
const NAME = process.env.NAME || 'House Control Lab';

const bridge = new Bridge(NAME, uuid.generate(`house-control-lab:${NAME}`));
bridge.getService(Service.AccessoryInformation)
  .setCharacteristic(Characteristic.Manufacturer, 'House Control')
  .setCharacteristic(Characteristic.Model, 'Bridge del lab')
  .setCharacteristic(Characteristic.SerialNumber, 'HC-LAB-1');

const log = (who, what, value) => console.log(`${new Date().toLocaleTimeString()}  ${who.padEnd(18)} ${what} → ${JSON.stringify(value)}`);

// Las características guardan su propio valor; un setter solo tiene que aceptarlo.
function watch(name, service, characteristic) {
  service.getCharacteristic(characteristic).on('set', (value, done) => { log(name, characteristic.name || 'valor', value); done(); });
}

function accessory(name, category) {
  const a = new Accessory(name, uuid.generate(`house-control-lab:${NAME}:${name}`));
  a.category = category;
  a.getService(Service.AccessoryInformation)
    .setCharacteristic(Characteristic.Manufacturer, 'House Control Lab')
    .setCharacteristic(Characteristic.Model, name)
    .setCharacteristic(Characteristic.SerialNumber, uuid.generate(name).slice(0, 8));
  bridge.addBridgedAccessory(a);
  return a;
}

function lamp(name, { dim = false, white = false, colour = false } = {}) {
  const a = accessory(name, Categories.LIGHTBULB);
  const s = a.addService(Service.Lightbulb, name);
  watch(name, s, Characteristic.On);
  if (dim) { s.getCharacteristic(Characteristic.Brightness).updateValue(70); watch(name, s, Characteristic.Brightness); }
  if (white) { s.getCharacteristic(Characteristic.ColorTemperature).updateValue(320); watch(name, s, Characteristic.ColorTemperature); }
  if (colour) {
    s.getCharacteristic(Characteristic.Hue).updateValue(30);
    s.getCharacteristic(Characteristic.Saturation).updateValue(60);
    watch(name, s, Characteristic.Hue);
    watch(name, s, Characteristic.Saturation);
  }
  return s;
}

function plug(name) {
  const a = accessory(name, Categories.OUTLET);
  const s = a.addService(Service.Outlet, name);
  watch(name, s, Characteristic.On);
  return s;
}

function airConditioner(name, roomTemp) {
  const a = accessory(name, Categories.AIR_CONDITIONER);
  const s = a.addService(Service.HeaterCooler, name);
  s.getCharacteristic(Characteristic.CurrentTemperature).updateValue(roomTemp);
  s.getCharacteristic(Characteristic.TargetHeaterCoolerState).updateValue(Characteristic.TargetHeaterCoolerState.COOL);
  s.getCharacteristic(Characteristic.CoolingThresholdTemperature).updateValue(24).setProps({ minValue: 16, maxValue: 30, minStep: 1 });
  s.getCharacteristic(Characteristic.HeatingThresholdTemperature).updateValue(22).setProps({ minValue: 16, maxValue: 30, minStep: 1 });
  s.getCharacteristic(Characteristic.RotationSpeed).setProps({ minValue: 0, maxValue: 100, minStep: 25 }).updateValue(50);
  s.getCharacteristic(Characteristic.SwingMode).updateValue(0);
  for (const c of [Characteristic.Active, Characteristic.TargetHeaterCoolerState, Characteristic.CoolingThresholdTemperature,
    Characteristic.HeatingThresholdTemperature, Characteristic.RotationSpeed, Characteristic.SwingMode]) watch(name, s, c);
  // La unidad reporta lo que está haciendo a partir de lo que se le pidió.
  const current = () => {
    const active = s.getCharacteristic(Characteristic.Active).value === 1;
    const target = s.getCharacteristic(Characteristic.TargetHeaterCoolerState).value;
    const C = Characteristic.CurrentHeaterCoolerState;
    s.getCharacteristic(C).updateValue(!active ? C.INACTIVE : target === 1 ? C.HEATING : target === 2 ? C.COOLING : C.IDLE);
  };
  s.getCharacteristic(Characteristic.Active).on('change', current);
  s.getCharacteristic(Characteristic.TargetHeaterCoolerState).on('change', current);
  current();
  return s;
}

function sensor(name, value) {
  const a = accessory(name, Categories.SENSOR);
  const s = a.addService(Service.TemperatureSensor, name);
  s.getCharacteristic(Characteristic.CurrentTemperature).updateValue(value);
  return s;
}

lamp('Living Ceiling', { dim: true, white: true });
lamp('Floor Lamp', { dim: true });
lamp('TV Backlight', { dim: true, colour: true });
lamp('Kitchen Spots', { dim: true, white: true, colour: true });
plug('Bedside Plug');
const livingAC = airConditioner('Living AC', 26.5);
airConditioner('Bedroom AC', 25);
const thermometer = sensor('Living Thermometer', 26.5);

// La habitación se enfría mientras funciona el aire acondicionado del salón, y se calienta de nuevo cuando para.
setInterval(() => {
  const t = thermometer.getCharacteristic(Characteristic.CurrentTemperature);
  const on = livingAC.getCharacteristic(Characteristic.Active).value === 1;
  const goal = on ? livingAC.getCharacteristic(Characteristic.CoolingThresholdTemperature).value : 27;
  const next = Math.round((t.value + Math.sign(goal - t.value) * Math.min(0.2, Math.abs(goal - t.value))) * 10) / 10;
  if (next !== t.value) { t.updateValue(next); livingAC.getCharacteristic(Characteristic.CurrentTemperature).updateValue(next); }
}, 5000);

bridge.publish({
  username: process.env.USERNAME || '0E:5C:A1:AB:00:01',
  pincode: PIN,
  port: PORT,
  category: Categories.BRIDGE,
  advertiser: MDNSAdvertiser.CIAO,
});

console.log(`\n${NAME} está en la red (puerto ${PORT}).`);
console.log(`Añádelo en la app Casa: + → Añadir accesorio → Más opciones… → ${NAME}, código de configuración ${PIN}`);
console.log(`URI de configuración (para un código QR): ${bridge.setupURI()}\n`);
