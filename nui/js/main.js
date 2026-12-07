(() => {
  const resourceName =
    typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'zentrix_bedsregen'
  const vignette = document.getElementById('vignette')
  const helperText = document.getElementById('helper-text')
  const toasts = document.getElementById('toasts')

  function showNotification(data) {
    const type = ['info', 'success', 'error'].includes(data.type) ? data.type : 'info'
    const duration = typeof data.duration === 'number' ? data.duration : 3000

    const toast = document.createElement('div')
    toast.className = `toast ${type}`
    toast.textContent = data.message || ''
    toasts.appendChild(toast)

    requestAnimationFrame(() => toast.classList.add('visible'))
    setTimeout(() => {
      toast.classList.remove('visible')
      setTimeout(() => toast.remove(), 300)
    }, duration)
  }

  window.addEventListener('message', (event) => {
    const data = event.data || {}

    switch (data.action) {
      case 'show':
        vignette.classList.add('visible')
        break
      case 'hide':
        vignette.classList.remove('visible')
        break
      case 'setHelperText':
        helperText.textContent = data.text || ''
        break
      case 'showNotification':
        showNotification(data)
        break
    }
  })

  fetch(`https://${resourceName}/nuiLoaded`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: '{}',
  }).catch(() => {})
})()
