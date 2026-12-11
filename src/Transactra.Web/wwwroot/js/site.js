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
