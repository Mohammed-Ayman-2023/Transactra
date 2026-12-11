const canvas = document.querySelector('#report-chart');
if (canvas) {
    new Chart(canvas, {
        type: canvas.dataset.variant || 'bar',
        data: {
            labels: JSON.parse(canvas.dataset.labels),
            datasets: [{
                data: JSON.parse(canvas.dataset.values),
                backgroundColor: '#198479',
                borderColor: '#12685f',
                tension: 0.25
            }]
        },
        options: {
            maintainAspectRatio: false,
            animation: false,
            plugins: { legend: { display: false } },
            scales: { y: { beginAtZero: true } }
        }
    });
}
