import http from 'k6/http';
import { check, sleep } from 'k6';

const base = __ENV.TRANSACTRA_URL || 'http://127.0.0.1:5194';
const profiles = [
    { persona: 49, pages: ['/Application', '/MyAccounts'] },
    { persona: 2, pages: ['/Onboarding/Queue', '/Customers/Search'] },
    { persona: 5, pages: ['/Alerts', '/Cases'] },
    { persona: 1, pages: ['/Reports/Dashboard', '/Tiers'] },
];

export const options = {
    vus: 10,
    duration: '20s',
    tags: { application: 'Transactra' },
    thresholds: {
        http_req_failed: ['rate==0'],
        'http_req_duration{screen:/MyAccounts}': ['p(95)<1000'],
        'http_req_duration{screen:/Reports/Dashboard}': ['p(95)<3000'],
    },
};

export default function () {
    const profile = profiles[(__VU - 1) % profiles.length];
    const picker = http.get(base + '/Dev', { tags: {screen: 'dev-picker'} });
    const token = picker.html().find('input[name="__RequestVerificationToken"]').first().attr('value');
    const signIn = http.post(base + '/Dev/Select', { id: profile.persona, __RequestVerificationToken: token }, {
        redirects: 0, tags: {screen: 'dev-sign-in'},
    });
    check(signIn, { 'development sign-in redirects': r => r.status === 302 });

    for (const route of profile.pages) {
        const response = http.get(base + route, { tags: {screen: route} });
        check(response, { 'screen returns HTTP 200': r => r.status === 200 });
    }
    sleep(0.4);
}

export function handleSummary(data) {
    const timings = Object.fromEntries(Object.entries(data.metrics)
        .filter(([name]) => name === 'checks' || name === 'http_req_failed' || name.startsWith('http_req_duration'))
        .map(([name, metric]) => [name, metric.values]));
    return { stdout: JSON.stringify(timings, null, 2) + '\n' };
}
