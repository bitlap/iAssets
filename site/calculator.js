// Every amount stays in memory. Rates are user inputs, never external quotes.
const estimates = {
  dividend: ([shares, dps, tax]) => shares * dps * (100 - tax) / 100,
  yield: ([annual, price]) => annual / price * 100,
  deposit: ([principal, rate, months]) => principal * rate * months / 1200,
  cost: ([first, p1, second, p2, fees]) => (first * p1 + second * p2 + fees) / (first + second),
  currency: ([base, a, fxA, b, fxB]) => base + a * fxA + b * fxB,
  'passive-income': ([dividends, interest]) => (dividends + interest) / 12,
};

const calculator = document.querySelector('[data-calculator]');
const kind = calculator.dataset.calculator;
const fields = [...calculator.querySelectorAll('input')];
const output = calculator.querySelector('output');
const message = calculator.querySelector('[role=status]');
const format = new Intl.NumberFormat(document.documentElement.lang, {
  minimumFractionDigits: 2,
  maximumFractionDigits: ['cost', 'yield'].includes(kind) ? 6 : 2,
});
function update() {
  for (const field of fields) {
    const invalid = !field.validity.valid || !Number.isFinite(field.valueAsNumber);
    field.setAttribute('aria-invalid', String(invalid));
    field.nextElementSibling.hidden = !invalid;
  }
  const ok = fields.every(field => field.getAttribute('aria-invalid') === 'false');
  message.hidden = ok;
  output.value = ok
    ? format.format(estimates[kind](fields.map(field => field.valueAsNumber))) + (kind === 'yield' ? '%' : '')
    : '—';
}
calculator.addEventListener('input', update);
calculator.querySelector('button').addEventListener('click', () => {
  fields.forEach(field => { field.value = field.defaultValue; });
  update();
});
update();
