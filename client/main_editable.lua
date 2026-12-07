---@param label string
---@param duration integer
---@param animation table?
---@return boolean
ShowProgressBar = function(label, duration, animation)
    return lib.progressCircle({
        label = label,
        duration = duration,
        anim = animation
    }) or false
end

---@param message string
---@param notifyType 'success' | 'info' | 'error'
ShowNotification = function(message, notifyType)
    lib.notify({
        description = message,
        type = notifyType
    })
end
