// Confirmation dialog for forms with data-confirm="..."
const confirmation = document.querySelector('#txConfirmModal');
let pending;
document.addEventListener('submit', event => {
    const form = event.target;
    const message = form.dataset.confirm || event.submitter?.dataset.confirm;
    if (!message || form.dataset.confirmed) return;
    event.preventDefault();
    pending = {form, button:event.submitter};
    confirmation.querySelector('p').textContent = message;
    confirmation.showModal();
});
confirmation.querySelector('.btn-light').onclick = () => confirmation.close();
confirmation.querySelector('.btn-primary').onclick = () => {
    confirmation.close();
    pending.form.dataset.confirmed = 'yes';
    pending.form.requestSubmit(pending.button);
    delete pending.form.dataset.confirmed;
};

// Mobile sidebar: the menu button opens it; the scrim, Escape or a link closes it.
const navToggle = document.querySelector('[data-nav-toggle]');
if (navToggle) {
    const setNav = open => {
        document.body.classList.toggle('tx-nav-open', open);
        navToggle.setAttribute('aria-expanded', String(open));
        navToggle.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
        if (open) document.querySelector('.tx-sidebar a')?.focus();
    };
    navToggle.addEventListener('click', () => setNav(!document.body.classList.contains('tx-nav-open')));
    document.querySelector('[data-nav-close]')?.addEventListener('click', () => setNav(false));
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && document.body.classList.contains('tx-nav-open')) { setNav(false); navToggle.focus(); } });
    document.querySelectorAll('.tx-sidebar a').forEach(a => a.addEventListener('click', () => setNav(false)));
}

// ---- Small page behaviours (kept here, not inline, so the Content-Security-Policy can forbid inline script) ----

// Forms that move money or take a while: disable the button after the first submit (data-busy="…" also relabels it).
document.addEventListener('submit', event => {
    const form = event.target;
    if (event.defaultPrevented) return;
    const button = event.submitter;
    if (form.matches('[data-disable-on-submit]') || button?.dataset.busy) {
        setTimeout(() => { if (button) { button.disabled = true; if (button.dataset.busy) button.textContent = button.dataset.busy; } }, 0);
    }
});

// Print buttons.
document.querySelectorAll('[data-print]').forEach(b => b.addEventListener('click', () => window.print()));

// Read-only inputs that select their text on focus (invitation links).
document.querySelectorAll('[data-select-on-focus]').forEach(i => i.addEventListener('focus', () => i.select()));

// Colour picker mirrored into a text field (organization brand colour).
document.querySelectorAll('[data-mirror]').forEach(picker => {
    const target = document.querySelector(picker.dataset.mirror);
    if (!target) return;
    picker.addEventListener('input', () => { target.value = picker.value.toUpperCase(); });
    target.addEventListener('input', () => { if (/^#[0-9a-f]{6}$/i.test(target.value)) picker.value = target.value; });
});

// Organization sign-up: suggest the address from the name until the user edits it.
document.querySelectorAll('[data-slug-source]').forEach(source => {
    const slug = document.querySelector(source.dataset.slugSource);
    if (!slug) return;
    let edited = slug.value.length > 0;
    slug.addEventListener('input', () => { edited = true; });
    source.addEventListener('input', () => {
        if (edited) return;
        slug.value = source.value.toLowerCase().normalize('NFKD').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40);
    });
});

// Tiers: choosing a tier fills its current limits.
const tierSelect = document.querySelector('#tier[data-tier-limits]');
if (tierSelect) tierSelect.addEventListener('change', e => {
    const o = e.target.selectedOptions[0];
    document.querySelector('#single').value = o.dataset.single;
    document.querySelector('#daily').value = o.dataset.daily;
});

// Open account: show only the fields for the chosen account type.
const accountType = document.querySelector('#Type[data-account-type]');
if (accountType) {
    const fields = () => document.querySelectorAll('[data-kind]').forEach(el => {
        el.hidden = el.dataset.kind !== accountType.value;
        el.querySelector('input').disabled = el.hidden;
    });
    accountType.addEventListener('change', fields);
    fields();
}

// Record deposit: filter the account list as the officer types.
const depositFilter = document.querySelector('#filter[data-filter-select]');
if (depositFilter) depositFilter.addEventListener('input', e => {
    const select = document.querySelector(depositFilter.dataset.filterSelect);
    const term = e.target.value.trim().toLowerCase();
    for (const o of select.options) o.hidden = !!o.value && !o.text.toLowerCase().includes(term);
    if (select.selectedOptions[0]?.hidden) select.value = '';
});
