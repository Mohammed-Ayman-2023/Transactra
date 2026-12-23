// Confirmation dialog for forms with data-confirm="..."
const confirmation = document.querySelector('#txConfirmModal');
let pending;
document.addEventListener('submit', event => {
    const form = event.target;
    if (!form.dataset.confirm || form.dataset.confirmed) return;
    event.preventDefault();
    pending = {form, button:event.submitter};
    confirmation.querySelector('p').textContent = form.dataset.confirm;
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
