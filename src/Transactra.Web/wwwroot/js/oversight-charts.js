// One-series charts for the dashboard and reports. Mint series #34E39A on the dark emerald card surface.
const canvas = document.querySelector('#report-chart');
if (canvas) {
    const series = '#34E39A', ink = '#f3f7f5', muted = '#8b9b95', grid = 'rgba(255,255,255,.06)', axis = 'rgba(255,255,255,.14)';
    const line = (canvas.dataset.variant || 'bar') === 'line';
    const font = { family: getComputedStyle(document.body).fontFamily, size: 12 };
    const format = v => Number(v).toLocaleString('en-US', { maximumFractionDigits: 2 });
    const ctx = canvas.getContext('2d');
    const height = canvas.parentElement.clientHeight || 300;
    let fill = 'rgba(52,227,154,.1)';
    let bars = series;
    if (line) {
        const g = ctx.createLinearGradient(0, 0, 0, height);
        g.addColorStop(0, 'rgba(52,227,154,.32)'); g.addColorStop(1, 'rgba(52,227,154,0)');
        fill = g;
    } else {
        const g = ctx.createLinearGradient(0, 0, 0, height);
        g.addColorStop(0, '#5df2b4'); g.addColorStop(1, '#0f7a52');
        bars = g;
    }
    new Chart(canvas, {
        type: line ? 'line' : 'bar',
        data: {
            labels: JSON.parse(canvas.dataset.labels),
            datasets: [{
                data: JSON.parse(canvas.dataset.values),
                backgroundColor: line ? fill : bars,
                hoverBackgroundColor: line ? fill : '#7ff0c0',
                borderColor: series,
                borderWidth: line ? 2.5 : 0,
                borderRadius: line ? 0 : { topLeft: 8, topRight: 8 },
                borderSkipped: 'start',
                maxBarThickness: 28,
                categoryPercentage: .7,
                fill: line,
                tension: .3,
                cubicInterpolationMode: 'monotone',
                pointRadius: line ? 0 : undefined,
                pointHoverRadius: 6,
                pointHitRadius: 14,
                pointBackgroundColor: series,
                pointBorderColor: '#060807',
                pointBorderWidth: 2
            }]
        },
        options: {
            maintainAspectRatio: false,
            animation: false,
            interaction: { mode: 'index', intersect: false },
            plugins: {
                legend: { display: false },
                tooltip: {
                    backgroundColor: '#131b18', borderColor: 'rgba(52,227,154,.3)', borderWidth: 1, titleColor: '#fff', bodyColor: '#c4cfca',
                    padding: 10, cornerRadius: 12, displayColors: false, titleFont: { ...font, weight: '600' }, bodyFont: font,
                    callbacks: { label: c => format(c.parsed.y) }
                }
            },
            scales: {
                x: { grid: { display: false }, border: { color: axis }, ticks: { color: muted, font, maxRotation: 0, autoSkipPadding: 12 } },
                y: { beginAtZero: true, grid: { color: grid }, border: { display: false }, ticks: { color: muted, font, padding: 8, callback: format } }
            },
            color: ink
        }
    });
}
