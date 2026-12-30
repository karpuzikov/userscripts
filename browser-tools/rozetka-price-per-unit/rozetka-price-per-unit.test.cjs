const assert = require('node:assert/strict');
const { test } = require('node:test');
const { findQuantityInTitleForTypedUnit: quantity, detectUnits, findPackSize, parseDecimalPrice } = require('./Rozetka_Price_per_Unit.user.js');

test('reads quantities in the typed unit, multipacks and counted words', () => {
  assert.equal(quantity('SSD диск Kingston NV3 1TB M.2 2280 NVMe PCIe 4.0 x4 (SNV3S/1000G)', 'GB'), 1000);
  assert.equal(quantity('Kingston Fury 32GB (2x16GB) DDR5', 'гб'), 32);
  assert.equal(quantity('Вода мінеральна Моршинська 6 шт х 1,5 л', 'л'), 9);
  assert.equal(quantity('Вода Моршинська 1.5 л x 6 шт', 'мл'), 9000);
  assert.equal(quantity('Вода Моршинська 1.5 л x 6 шт', 'шт'), 6);
  assert.equal(quantity('Туалетний папір Zewa 8 рулонів', 'рулон'), 8);
  assert.equal(quantity('Павербанк Xiaomi 20000 mAh', 'mAh'), 20000);
  assert.equal(quantity('Смартфон 8/256GB', 'г'), null);
  assert.equal(quantity('Кава в зернах 1 кг', 'г'), 1000);
  assert.equal(quantity('Набір пива Ципа №2 12 банок 5-7,9% 0,5 л', 'л'), 6);
  assert.equal(quantity('Пиво Krombacher Pils 4.8% 5 л', 'л'), 5);
  assert.equal(quantity('Туалетний папір 8 рулонів по 150 м', 'м'), 1200);
  assert.equal(quantity('Без кількості', 'GB'), null);
});

test('an X inside a model name is not a multipack multiplier', () => {
  assert.equal(quantity('SSD диск SANDISK SN850X 4TB M.2 2280 NVMe', 'TB'), 4);
  assert.equal(quantity('SSD диск SANDISK Optimus GX PRO 850X 4TB M.2 2280', 'TB'), 4);
  assert.equal(quantity('SSD диск SANDISK Optimus GX PRO 850X 2TB M.2 2280', 'TB'), 2);
  assert.equal(quantity('SSD диск SANDISK Optimus GX PRO 850X 1TB M.2 2280', 'GB'), 1000);
  assert.equal(quantity('Вода 6х 1,5 л', 'л'), 9);
  assert.equal(quantity('Вода 6 х 1,5 л', 'л'), 9);
  assert.equal(quantity('Вода 6 шт. по 1,5 л', 'л'), 9);
  assert.equal(quantity('SSD диск Apacer AS350X 256GB 2.5" SATAIII', 'GB'), 256);
  assert.equal(quantity('Apacer AS340X 240GB 2.5" SATAIII', 'GB'), 240);
  assert.equal(quantity('SSD диск Apacer AS2280P4X 256GB NVMe', 'GB'), 256);
});

test('counted words match their other plural forms', () => {
  const packOf24 = 'Упаковка енергетичного напою Red Bull 0.25 л x 24 банки (9002490100094)';
  const packOf12 = 'Упаковка енергетичного напою Red Bull 0.473 л х 12 банок (9002490212117)';
  for (const typed of ['банка', 'банки', 'банок']) {
    assert.equal(quantity(packOf24, typed), 24);
    assert.equal(quantity(packOf12, typed), 12);
  }
  assert.equal(quantity('Пиво 6 пляшок', 'пляшка'), 6);
  assert.equal(quantity('Серветки 3 пачки', 'пачка'), 3);
  assert.equal(quantity('Туалетний папір 8 рулонів', 'рулони'), 8);
});

test('detects the kinds of quantity the titles use and offers all their scales', () => {
  const kinds = (titles) => detectUnits(titles).map(({ scales }) => scales.join(' '));
  assert.deepEqual(kinds(['SSD 1TB M.2', 'SSD 256GB 2.5"', 'SSD 480GB']), ['MB GB TB']);
  assert.deepEqual(kinds(['Red Bull 0.25 л x 24 банки', 'Red Bull 0.355 л х 24 банки']), ['мл л', 'банка']);
  assert.deepEqual(kinds(['Дезодорант 150 мл', 'Дезодорант 50 мл', 'Дезодорант-стік, 50 г']), ['мл л']);
  assert.deepEqual(kinds(['Кава 1 кг', 'Кава 250 г']), ['г кг']);
  assert.deepEqual(kinds(['Чохол', 'Кабель']), []);
});

test('reads clothing pack sizes from the name or the product link', () => {
  assert.equal(findPackSize('Шкарпетки до щиколотки для чоловіків, 3 пари', ''), 3);
  assert.equal(findPackSize('Візерункові Чоловічі Слідки 7 Упаковок', ''), 7);
  assert.equal(findPackSize('Набір із 3 еластичних бавовняних боксерів', ''), 3);
  assert.equal(findPackSize('3-пак Звичайна посадка', ''), 3);
  assert.equal(findPackSize('Чоловік Синій Боксери', '/bokserki,-nabir-z-3-shtuk-siniy-o-5330459'), 3);
  assert.equal(findPackSize('Чоловік Синій Боксери', '/cholovik-siniy-bokseri-o-5330459'), 1);
  assert.equal(findPackSize('Шкарпетки з бавовною 5 pack', ''), 5);
  assert.equal(findPackSize('Боксери, 5 пар', ''), 5);
  assert.equal(findPackSize('5 пачек шкарпеток', ''), 5);
  assert.equal(findPackSize('3 пачка шкарпеток', ''), 3);
  assert.equal(parseDecimalPrice('1 299,00 UAH'), 1299);
  assert.equal(parseDecimalPrice('1.099,00 UAH'), 1099);
});
