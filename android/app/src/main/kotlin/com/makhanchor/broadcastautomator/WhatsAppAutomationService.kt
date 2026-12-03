package com.makhanchor.broadcastautomator

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.WindowManager
import androidx.core.content.FileProvider
import java.io.File
import java.net.URLEncoder
import java.util.ArrayDeque

/**
 * Accessibility service that drives WhatsApp to send a queued broadcast.
 * Opens each contact's chat, taps send, and advances until done, while a
 * system overlay (ProgressOverlayView) shows live progress on top of
 * WhatsApp.
 */
class WhatsAppAutomationService : AccessibilityService() {

    companion object {
        const val ACTION_START = "com.makhanchor.broadcastautomator.action.START"
        const val ACTION_STOP = "com.makhanchor.broadcastautomator.action.STOP"
        const val ACTION_PAUSE = "com.makhanchor.broadcastautomator.action.PAUSE"
        const val ACTION_RESUME = "com.makhanchor.broadcastautomator.action.RESUME"
        const val ACTION_PAUSE_RESUME = "com.makhanchor.broadcastautomator.action.PAUSE_RESUME"
        const val ACTION_PAUSE_BROADCAST = "com.makhanchor.broadcastautomator.action.PAUSE_BROADCAST"

        private const val POLL_MS = 400L
        private const val SETTLE_MS = 1200L
        private const val CONFIRM_MS = 1000L
        private const val CONFIRM_POLL_MS = 700L
        private const val CONFIRM_TEXT_TIMEOUT_MS = 5000L
        private const val CONFIRM_ATTACHMENT_TIMEOUT_MS = 9000L
        private const val SEND_TIMEOUT_MS = 14000L
        private const val SEND_ATTACHMENT_TIMEOUT_MS = 26000L
        private const val DELAY_BETWEEN_CONTACTS_MS = 800L

        private val SEND_LABELS = listOf(
            "send",
            "senden",
            "enviar",
            "envoyer",
            "invia",
            "kirim",
            "发送",
            "bhejein",
            "bhejo",
        )

        private var serviceInstance: WhatsAppAutomationService? = null
        fun instance() = serviceInstance

        fun isAccessibilityEnabled(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            return enabled.split(':').any { entry ->
                entry.contains(context.packageName) &&
                    entry.contains(WhatsAppAutomationService::class.java.simpleName)
            }
        }

        private var manualSendContactId: String? = null
        private var manualSendPhone: String? = null
        private var manualSendActive: Boolean = false

        fun prepareManualSend(contactId: String?, phone: String?) {
            manualSendContactId = contactId
            manualSendPhone = phone
            manualSendActive = !contactId.isNullOrEmpty() || !phone.isNullOrEmpty()
        }

        fun whatsAppPackage(context: Context): String? {
            val candidates = listOf("com.whatsapp", "com.whatsapp.w4b")
            return candidates.firstOrNull { pkg ->
                try {
                    context.packageManager.getPackageInfo(pkg, 0)
                    true
                } catch (_: Exception) {
                    false
                }
            }
        }

        fun normalizePhoneUtil(raw: String): String {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return ""

            var digits = trimmed.filter { it.isDigit() }
            if (digits.isEmpty()) return ""

            while (digits.startsWith("00")) {
                digits = digits.drop(2)
            }

            val hasPlus = trimmed.startsWith("+")
            if (hasPlus) {
                if (digits.startsWith("910") && digits.length == 13) {
                    digits = "91" + digits.substring(3)
                }
            } else {
                if (digits.startsWith("0") && digits.length == 11) {
                    digits = digits.drop(1)
                }
                if (digits.length == 10) {
                    digits = "91$digits"
                } else if (digits.startsWith("910") && digits.length == 13) {
                    digits = "91" + digits.substring(3)
                }
            }

            if (digits.length < 10) {
                return ""
            }

            return digits
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private enum class JobStep {
        IDLE,
        WAITING_DELAY,
        WAITING_SEND_BUTTON,
        PRE_SEND_COUNTDOWN,
        CONFIRMING_SEND,
    }

    private var job: WaJob? = null
    private var running = false
    private var paused = false
    private var stopped = false
    private var currentIndex = 0
    private var sent = 0
    private var failed = 0
    private var skipped = 0
    private var messagesSentSinceLastPause = 0
    private var elapsedRunTimeMs = 0L
    private var lastResumeTimeMs = 0L
    private var customStatusText: String? = null
    private var autoResumeRunnable: Runnable? = null
    private var autoResumeTargetTimeMs: Long = 0L

    private var currentStep: JobStep = JobStep.IDLE
    private var isProcessing = false
    private var executionToken: Long = 0L

    private var overlayView: ProgressOverlayView? = null

    private fun isPhoneCallActive(): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
            when (am.mode) {
                AudioManager.MODE_IN_CALL,
                AudioManager.MODE_IN_COMMUNICATION,
                AudioManager.MODE_RINGTONE -> true
                else -> false
            }
        } catch (_: Exception) {
            false
        }
    }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_START -> startJob()
                ACTION_STOP -> stopJob(false)
                ACTION_PAUSE -> pauseJob()
                ACTION_RESUME -> resumeJob()
                ACTION_PAUSE_RESUME -> if (paused) resumeJob() else pauseJob()
                ACTION_PAUSE_BROADCAST -> pauseBroadcastAndExit()
            }
        }
    }

    // ---- Lifecycle ----

    override fun onServiceConnected() {
        super.onServiceConnected()
        serviceInstance = this
        val filter = IntentFilter().apply {
            addAction(ACTION_START)
            addAction(ACTION_STOP)
            addAction(ACTION_PAUSE)
            addAction(ACTION_RESUME)
            addAction(ACTION_PAUSE_RESUME)
            addAction(ACTION_PAUSE_BROADCAST)
        }
        registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (manualSendActive && event != null) {
            if (event.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED) {
                val source = event.source
                val vid = source?.viewIdResourceName?.lowercase() ?: ""
                val desc = (event.contentDescription ?: source?.contentDescription)?.toString()?.lowercase() ?: ""
                val text = (event.text?.joinToString(" ") ?: source?.text?.toString())?.lowercase() ?: ""

                val isVoice = desc.contains("voice") || desc.contains("mic") ||
                    desc.contains("audio") || desc.contains("record")

                val isSend = !isVoice && (
                    vid.contains("send") ||
                    (desc.isNotEmpty() && SEND_LABELS.any { desc == it || desc.contains(it) }) ||
                    (text.isNotEmpty() && SEND_LABELS.any { text == it || text.contains(it) })
                )

                if (isSend) {
                    val cid = manualSendContactId
                    val cPhone = manualSendPhone
                    manualSendActive = false
                    manualSendContactId = null
                    manualSendPhone = null

                    if (!cid.isNullOrEmpty()) {
                        LocalDbSync.update(this, "contacts", cid, mapOf("status" to "Sent"))
                        BroadcastStore.recordContactResult(this, cid, "", cPhone ?: "", "Sent")
                    } else if (!cPhone.isNullOrEmpty()) {
                        BroadcastStore.recordContactResult(this, "", "", cPhone, "Sent")
                    }

                    mainHandler.postDelayed({
                        performGlobalAction(GLOBAL_ACTION_BACK)
                        mainHandler.postDelayed({
                            relaunchApp()
                        }, 400L)
                    }, 500L)
                }
            }
        }
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onDestroy() {
        cancelAutoResume()
        try {
            unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
        hideOverlay()
        serviceInstance = null
        super.onDestroy()
    }

    override fun onUnbind(intent: Intent?): Boolean {
        stopJob(true)
        return super.onUnbind(intent)
    }

    // ---- Job control ----

    private fun startJob() {
        val loaded = BroadcastStore.loadJob(this) ?: return
        if (running) return
        if (loaded.contacts.isEmpty()) return

        val statusObj = BroadcastStore.getStatus(this)
        val savedCampaignId = statusObj.optString("campaignId", "")
        val savedIndex = statusObj.optInt("currentIndex", 0)
        val resumeIndex = if (savedCampaignId == loaded.campaignId && savedIndex > 0) {
            savedIndex
        } else {
            0
        }

        job = loaded
        running = true
        paused = false
        stopped = false
        currentIndex = resumeIndex
        sent = if (resumeIndex > 0) statusObj.optInt("sent", 0) else 0
        failed = if (resumeIndex > 0) statusObj.optInt("failed", 0) else 0
        skipped = if (resumeIndex > 0) statusObj.optInt("skipped", 0) else 0
        messagesSentSinceLastPause = 0
        cancelAutoResume()
        elapsedRunTimeMs = 0L
        lastResumeTimeMs = System.currentTimeMillis()
        customStatusText = null
        currentStep = JobStep.IDLE
        isProcessing = false
        executionToken++

        if (resumeIndex == 0) {
            BroadcastStore.setStartTime(this, System.currentTimeMillis())
            loaded.contacts.forEach { c ->
                BroadcastStore.recordContactResult(this, c.id, c.name, c.phone, "Pending")
            }
        }

        updateCampaign(mapOf("status" to "Sending", "current_index" to currentIndex))
        pushStatus()
        showOverlay()
        processNext()
    }

    private fun pauseJob(reason: String? = null) {
        if (!running || paused) return
        paused = true
        elapsedRunTimeMs += System.currentTimeMillis() - lastResumeTimeMs

        // Cancel any pending callbacks and bump execution token to drop in-flight tasks
        executionToken++
        mainHandler.removeCallbacksAndMessages(null)
        isProcessing = false

        if (!reason.isNullOrEmpty()) {
            customStatusText = reason
        }

        // If the user paused right after WhatsApp's send button was clicked, finalize this contact as Sent
        // so it won't be duplicated upon resume
        val j = job
        if (currentStep == JobStep.CONFIRMING_SEND && j != null && currentIndex < j.contacts.size) {
            val contact = j.contacts[currentIndex]
            sent++
            messagesSentSinceLastPause++
            markContact(contact, "Sent")
            currentIndex++
            currentStep = JobStep.WAITING_DELAY
        }

        pushStatus()
        updateOverlay()
    }

    private fun scheduleAutoResume(minutes: Int, prefix: String = "Auto-paused") {
        cancelAutoResume()
        if (minutes <= 0) return
        val durationMs = minutes * 60 * 1000L
        autoResumeTargetTimeMs = System.currentTimeMillis() + durationMs

        val runnable = object : Runnable {
            override fun run() {
                if (!running || !paused || stopped) {
                    cancelAutoResume()
                    return
                }
                val remainingMs = autoResumeTargetTimeMs - System.currentTimeMillis()
                if (remainingMs <= 0) {
                    cancelAutoResume()
                    customStatusText = "Auto-resuming now..."
                    updateOverlay()
                    resumeJob()
                } else {
                    val remainingSec = (remainingMs + 999) / 1000
                    val mins = remainingSec / 60
                    val secs = remainingSec % 60
                    val timeStr = if (mins > 0) "${mins}m ${secs}s" else "${secs}s"
                    customStatusText = "$prefix • Resumes in $timeStr"
                    updateOverlay()
                    mainHandler.postDelayed(this, 1000L)
                }
            }
        }
        autoResumeRunnable = runnable
        mainHandler.post(runnable)
    }

    private fun cancelAutoResume() {
        autoResumeRunnable?.let { mainHandler.removeCallbacks(it) }
        autoResumeRunnable = null
        autoResumeTargetTimeMs = 0L
    }

    private fun pauseBroadcastAndExit() {
        if (!running) return
        cancelAutoResume()
        pauseJob("Broadcast Paused")
        updateCampaign(mapOf("status" to "Paused", "current_index" to currentIndex))
        hideOverlay()
        relaunchApp()
    }

    private fun resumeJob() {
        if (!running || !paused) return
        cancelAutoResume()
        paused = false
        elapsedRunTimeMs = 0L
        lastResumeTimeMs = System.currentTimeMillis()
        customStatusText = null
        messagesSentSinceLastPause = 0
        isProcessing = false

        // Generate new token for the resumed session
        executionToken++
        val token = executionToken

        pushStatus()
        showOverlay()
        updateOverlay()
        updateCampaign(mapOf("status" to "Sending", "current_index" to currentIndex))

        val stepBeforePause = currentStep
        if (stepBeforePause == JobStep.WAITING_DELAY) {
            // We were waiting between contacts (or finalized the previous contact upon pause).
            // Give a 1.5s grace settle window before proceeding to the next contact.
            mainHandler.postDelayed({
                if (token == executionToken && running && !paused && !stopped) {
                    processNext()
                }
            }, 1500L)
        } else {
            // We were in the middle of preparing or waiting for a send that was interrupted.
            // Cleanly restart from currentIndex:
            currentStep = JobStep.IDLE
            mainHandler.post {
                if (token == executionToken && running && !paused && !stopped) {
                    processNext()
                }
            }
        }
    }

    private fun stopJob(quiet: Boolean) {
        if (!running) return
        cancelAutoResume()
        running = false
        stopped = true
        isProcessing = false
        executionToken++
        mainHandler.removeCallbacksAndMessages(null)

        BroadcastStore.setEndTime(this, System.currentTimeMillis())
        job?.let {
            updateCampaign(mapOf("status" to "Stopped"))
            BroadcastStore.clearJob(this)
        }
        pushStatus()
        if (!quiet) {
            mainHandler.postDelayed({
                hideOverlay()
                relaunchApp()
            }, 800)
        } else {
            hideOverlay()
        }
    }

    private fun finishJob() {
        cancelAutoResume()
        running = false
        isProcessing = false
        executionToken++
        mainHandler.removeCallbacksAndMessages(null)

        BroadcastStore.setEndTime(this, System.currentTimeMillis())
        val j = job
        if (j != null) {
            updateCampaign(mapOf("status" to "Completed", "current_index" to j.contacts.size))
            BroadcastStore.clearJob(this)
        }
        pushStatus()
        mainHandler.postDelayed({
            hideOverlay()
            relaunchApp()
        }, 2500)
    }

    // ---- Send loop ----

    private fun processNext() {
        val j = job ?: return
        if (!running || stopped || paused) return
        if (isProcessing) return

        // 1. Auto pause by message count check
        if (j.pauseAfterMessages > 0 && messagesSentSinceLastPause >= j.pauseAfterMessages) {
            val msgs = j.pauseAfterMessages
            messagesSentSinceLastPause = 0
            pauseJob("Auto-paused ($msgs msgs)")
            if (j.autoResumeMinutes > 0) {
                scheduleAutoResume(j.autoResumeMinutes, "Auto-paused ($msgs msgs)")
            }
            return
        }

        // 2. Auto pause by time check
        if (j.autoPauseMinutes > 0) {
            val activeTimeMs = elapsedRunTimeMs + (System.currentTimeMillis() - lastResumeTimeMs)
            if (activeTimeMs >= j.autoPauseMinutes * 60 * 1000) {
                val mins = j.autoPauseMinutes
                pauseJob("Auto-paused (${mins}m)")
                if (j.autoResumeMinutes > 0) {
                    scheduleAutoResume(j.autoResumeMinutes, "Auto-paused (${mins}m)")
                }
                return
            }
        }

        // Phone call check
        if (isPhoneCallActive()) {
            pauseJob("Paused: Phone call active")
            return
        }

        if (currentIndex >= j.contacts.size) {
            finishJob()
            return
        }

        isProcessing = true
        currentStep = JobStep.WAITING_SEND_BUTTON
        executionToken++
        val token = executionToken

        updateOverlay()
        val contact = j.contacts[currentIndex]
        launchChat(j, contact, attempt = 1, token = token)
    }

    private fun launchChat(j: WaJob, contact: WaContact, attempt: Int, token: Long) {
        if (token != executionToken || !running || stopped || paused) {
            isProcessing = false
            return
        }

        val pkg = whatsAppPackage()
        if (pkg == null) {
            handleFailure(contact, token)
            return
        }
        val phone = normalizePhone(contact.phone)
        if (phone.isEmpty()) {
            handleInvalid(contact, token)
            return
        }

        val message = resolveMessage(j.message, contact)
        val intent = buildChatIntent(j, pkg, phone, message)
        intent.setPackage(pkg)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
        } catch (_: Exception) {
            handleFailure(contact, token)
            return
        }
        mainHandler.postDelayed(
            {
                if (token == executionToken && running && !stopped && !paused) {
                    waitForSendButton(j, contact, attempt, 0L, token)
                }
            },
            SETTLE_MS,
        )
    }

    private fun buildChatIntent(
        j: WaJob,
        pkg: String,
        phone: String,
        message: String,
    ): Intent {
        val validAttachments = j.attachments.filter { it.path.isNotEmpty() && File(it.path).exists() }
        return when {
            validAttachments.size > 1 -> {
                val uriList = ArrayList<Uri>()
                validAttachments.forEach { att ->
                    val file = File(att.path)
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                    uriList.add(uri)
                    grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                var commonMime = "*/*"
                val mimeTypes = validAttachments.map { it.mimeType.lowercase() }.toSet()
                if (mimeTypes.all { it.startsWith("image/") }) {
                    commonMime = "image/*"
                } else if (mimeTypes.all { it.startsWith("video/") }) {
                    commonMime = "video/*"
                } else if (mimeTypes.all { it.startsWith("audio/") }) {
                    commonMime = "audio/*"
                }
                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = commonMime
                    if (message.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, message)
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uriList)
                    val clipData = ClipData.newUri(contentResolver, "attachment_0", uriList.first())
                    for (i in 1 until uriList.size) {
                        clipData.addItem(ClipData.Item(uriList[i]))
                    }
                    this.clipData = clipData
                    putExtra("jid", "$phone@s.whatsapp.net")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            validAttachments.size == 1 -> {
                val att = validAttachments.first()
                val file = File(att.path)
                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                Intent(Intent.ACTION_SEND).apply {
                    type = att.mimeType.ifEmpty { "*/*" }
                    if (message.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, message)
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newUri(contentResolver, "attachment", uri)
                    putExtra("jid", "$phone@s.whatsapp.net")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            !j.attachmentPath.isNullOrEmpty() && !j.attachmentMime.isNullOrEmpty() && File(j.attachmentPath).exists() -> {
                val file = File(j.attachmentPath)
                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                Intent(Intent.ACTION_SEND).apply {
                    type = j.attachmentMime
                    if (message.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, message)
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newUri(contentResolver, "attachment", uri)
                    putExtra("jid", "$phone@s.whatsapp.net")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            else -> {
                val encoded = Uri.encode(message)
                val link = "https://api.whatsapp.com/send?phone=$phone&text=$encoded"
                Intent(Intent.ACTION_VIEW, Uri.parse(link))
            }
        }
    }

    private fun waitForSendButton(
        j: WaJob,
        contact: WaContact,
        attempt: Int,
        elapsed: Long,
        token: Long,
    ) {
        if (token != executionToken || !running || stopped || paused) return

        if (isPhoneCallActive()) {
            pauseJob("Paused: Phone call active")
            return
        }

        val root = rootInActiveWindow ?: run {
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        waitForSendButton(j, contact, attempt, elapsed + POLL_MS, token)
                    }
                },
                POLL_MS,
            )
            return
        }

        val rootPkg = root.packageName?.toString() ?: ""
        if (!isWhatsAppWindow(rootPkg)) {
            val isCallUi = rootPkg.contains("dialer", ignoreCase = true) ||
                           rootPkg.contains("incall", ignoreCase = true) ||
                           rootPkg.contains("telecom", ignoreCase = true) ||
                           rootPkg.contains("phone", ignoreCase = true)
            if (isCallUi) {
                pauseJob("Paused: Phone call active")
                return
            }

            // Still on our app (or another window) while WhatsApp loads.
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        waitForSendButton(j, contact, attempt, elapsed + POLL_MS, token)
                    }
                },
                POLL_MS,
            )
            return
        }

        // 1. Check for modal error dialogs (e.g. "isn't on WhatsApp", "invalid number")
        if (detectAndDismissWhatsAppDialog(root)) {
            handleInvalid(contact, token)
            return
        }

        // 2. Populate input / caption if inside chat or media composer
        val message = resolveMessage(j.message, contact)
        val hasAttachments = hasJobAttachments(j)
        if (hasAttachments && message.isNotEmpty()) {
            populateCaptionIfPresent(root, message)
        } else if (!hasAttachments && message.isNotEmpty()) {
            populateChatInputIfEmpty(root, message)
        }

        // 3. Look for enabled send button
        val send = findSendButton(root)
        if (send != null && send.isEnabled) {
            val preSendDelay = j.preSendDelaySeconds
            if (preSendDelay > 0) {
                currentStep = JobStep.PRE_SEND_COUNTDOWN
                startPreSendCountdown(j, contact, attempt, preSendDelay, token)
            } else {
                executeSendClick(j, contact, attempt, token)
            }
            return
        }

        // 4. Recovery: If after 3.2s or 6.4s we are still not inside a chat/composer (e.g. stuck on HomeActivity)
        if ((elapsed == 3200L || elapsed == 6400L) && !isInsideChat(root)) {
            dismissSearchModeIfActive(root)
            relaunchChatIntent(j, contact)
        }

        val timeoutMs = if (hasAttachments) SEND_ATTACHMENT_TIMEOUT_MS else SEND_TIMEOUT_MS
        if (elapsed >= timeoutMs) {
            retryOrFail(j, contact, attempt, token)
        } else {
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        waitForSendButton(j, contact, attempt, elapsed + POLL_MS, token)
                    }
                },
                POLL_MS,
            )
        }
    }

    private fun hasJobAttachments(j: WaJob): Boolean {
        if (j.attachments.any { it.path.isNotEmpty() && File(it.path).exists() }) return true
        return !j.attachmentPath.isNullOrEmpty() &&
            !j.attachmentMime.isNullOrEmpty() &&
            File(j.attachmentPath).exists()
    }

    private fun startPreSendCountdown(
        j: WaJob,
        contact: WaContact,
        attempt: Int,
        secondsRemaining: Int,
        token: Long,
    ) {
        if (token != executionToken || !running || stopped || paused) return

        if (isPhoneCallActive()) {
            pauseJob("Paused: Phone call active")
            return
        }

        if (secondsRemaining <= 0) {
            customStatusText = null
            updateOverlay()
            executeSendClick(j, contact, attempt, token)
            return
        }

        customStatusText = "Sending in ${secondsRemaining}s..."
        updateOverlay()

        mainHandler.postDelayed(
            {
                if (token == executionToken && running && !stopped && !paused) {
                    startPreSendCountdown(j, contact, attempt, secondsRemaining - 1, token)
                }
            },
            1000L,
        )
    }

    private fun executeSendClick(
        j: WaJob,
        contact: WaContact,
        attempt: Int,
        token: Long,
    ) {
        if (token != executionToken || !running || stopped || paused) return

        if (isPhoneCallActive()) {
            pauseJob("Paused: Phone call active")
            return
        }

        customStatusText = null
        val root = rootInActiveWindow
        val send = if (root != null && isWhatsAppWindow(root.packageName?.toString())) {
            findSendButton(root)
        } else {
            null
        }

        if (send != null && send.isEnabled) {
            val clicked = performClickOnNearestClickable(send)
            if (!clicked) {
                retryOrFail(j, contact, attempt, token)
                return
            }
            val hasAttachments = hasJobAttachments(j)
            currentStep = JobStep.CONFIRMING_SEND
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        confirmSendAndVerify(j, contact, attempt, CONFIRM_MS, 0, hasAttachments, token)
                    }
                },
                CONFIRM_MS,
            )
        } else {
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        waitForSendButton(j, contact, attempt, 0L, token)
                    }
                },
                POLL_MS,
            )
        }
    }

    /**
     * Verifies that WhatsApp actually dispatched the message or closed the media composer
     * before marking the contact as Sent. Retries the click if the Send button is still
     * present (e.g. while video preview finishes preparing), and marks Failed if stuck.
     */
    private fun confirmSendAndVerify(
        j: WaJob,
        contact: WaContact,
        attempt: Int,
        confirmElapsed: Long,
        extraClickRetries: Int,
        hasAttachments: Boolean,
        token: Long,
    ) {
        if (token != executionToken || !running || stopped || paused) return

        if (isPhoneCallActive()) {
            pauseJob("Paused: Phone call active")
            return
        }

        val root = rootInActiveWindow
        val rootPkg = root?.packageName?.toString() ?: ""

        if (root != null && isWhatsAppWindow(rootPkg)) {
            if (detectAndDismissWhatsAppDialog(root)) {
                handleInvalid(contact, token)
                return
            }
            if (detectAndDismissMediaErrorDialog(root)) {
                handleFailure(contact, token)
                return
            }

            val stillSend = findSendButton(root)
            val stillCaption = if (hasAttachments) findCaptionInput(root) else null

            // Confirmed dispatched: send button disappeared (and media composer closed for attachments)
            if (stillSend == null && (!hasAttachments || stillCaption == null)) {
                markSent(contact)
                return
            }

            // If still sitting on composer/chat with Send button visible, tap Send again (up to 2 extra tries)
            var nextRetries = extraClickRetries
            if (stillSend != null && stillSend.isEnabled && confirmElapsed >= 1600L && extraClickRetries < 2) {
                performClickOnNearestClickable(stillSend)
                nextRetries++
            }

            val timeoutMs = if (hasAttachments) CONFIRM_ATTACHMENT_TIMEOUT_MS else CONFIRM_TEXT_TIMEOUT_MS
            if (confirmElapsed >= timeoutMs) {
                retryOrFail(j, contact, attempt, token)
                return
            }

            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        confirmSendAndVerify(
                            j,
                            contact,
                            attempt,
                            confirmElapsed + CONFIRM_POLL_MS,
                            nextRetries,
                            hasAttachments,
                            token,
                        )
                    }
                },
                CONFIRM_POLL_MS,
            )
        } else {
            val timeoutMs = if (hasAttachments) CONFIRM_ATTACHMENT_TIMEOUT_MS else CONFIRM_TEXT_TIMEOUT_MS
            if (confirmElapsed >= timeoutMs) {
                retryOrFail(j, contact, attempt, token)
                return
            }
            mainHandler.postDelayed(
                {
                    if (token == executionToken && running && !stopped && !paused) {
                        confirmSendAndVerify(
                            j,
                            contact,
                            attempt,
                            confirmElapsed + CONFIRM_POLL_MS,
                            extraClickRetries,
                            hasAttachments,
                            token,
                        )
                    }
                },
                CONFIRM_POLL_MS,
            )
        }
    }

    private fun retryOrFail(j: WaJob, contact: WaContact, attempt: Int, token: Long) {
        if (token != executionToken || !running || stopped || paused) return
        if (j.autoRetry && attempt <= 1) {
            launchChat(j, contact, attempt + 1, token)
        } else {
            handleFailure(contact, token)
        }
    }

    private fun handleInvalid(contact: WaContact, token: Long) {
        if (token != executionToken || !running || stopped) return
        val j = job ?: return
        customStatusText = null
        isProcessing = false
        currentStep = JobStep.WAITING_DELAY

        if (j.skipInvalid) {
            skipped++
            markContact(contact, "Skipped")
        } else {
            failed++
            markContact(contact, "Failed")
        }
        currentIndex++
        pushStatus()

        executionToken++
        val nextToken = executionToken
        mainHandler.postDelayed({
            if (nextToken == executionToken && running && !stopped && !paused) {
                processNext()
            }
        }, DELAY_BETWEEN_CONTACTS_MS)
    }

    private fun handleFailure(contact: WaContact, token: Long) {
        if (token != executionToken || !running || stopped) return
        customStatusText = null
        isProcessing = false
        currentStep = JobStep.WAITING_DELAY

        failed++
        markContact(contact, "Failed")
        currentIndex++
        pushStatus()

        executionToken++
        val nextToken = executionToken
        mainHandler.postDelayed({
            if (nextToken == executionToken && running && !stopped && !paused) {
                processNext()
            }
        }, DELAY_BETWEEN_CONTACTS_MS)
    }

    private fun markSent(contact: WaContact) {
        if (!running || stopped) return
        customStatusText = null
        isProcessing = false
        currentStep = JobStep.WAITING_DELAY

        sent++
        messagesSentSinceLastPause++
        markContact(contact, "Sent")
        currentIndex++
        pushStatus()

        val j = job
        val base = (j?.delaySeconds ?: 6) * 1000L
        val extra = if (j?.randomizeDelay == true) {
            ((0..6000).random() - 3000).toLong()
        } else {
            0L
        }
        val totalDelay = (base + extra).coerceAtLeast(1500L)

        executionToken++
        val nextToken = executionToken
        mainHandler.postDelayed(
            {
                if (nextToken == executionToken && running && !stopped && !paused) {
                    processNext()
                }
            },
            totalDelay,
        )
    }

    private fun markContact(contact: WaContact, status: String) {
        BroadcastStore.recordContactResult(this, contact.id, contact.name, contact.phone, status)
        if (contact.id.isNotEmpty()) {
            LocalDbSync.update(this, "contacts", contact.id, mapOf("status" to status))
        }
    }

    private fun updateCampaign(fields: Map<String, Any>) {
        val campaignId = job?.campaignId ?: return
        LocalDbSync.update(this, "campaigns", campaignId, fields)
    }

    // ---- Overlay + state ----

    private fun currentState(): BroadcastState {
        val j = job
        val currentContact = j?.contacts?.getOrNull(currentIndex)
        return BroadcastState(
            campaignId = j?.campaignId ?: "",
            campaignName = j?.campaignName ?: "",
            running = running,
            paused = paused,
            currentIndex = currentIndex,
            total = j?.contacts?.size ?: 0,
            sent = sent,
            failed = failed,
            currentContactName = currentContact?.name ?: "",
            currentContactPhone = currentContact?.phone ?: "",
            delaySeconds = j?.delaySeconds ?: 6,
            statusText = customStatusText,
        )
    }

    private fun pushStatus() {
        val j = job
        BroadcastStore.setStatus(
            this,
            j?.campaignId,
            j?.campaignName,
            running,
            paused,
            currentIndex,
            j?.contacts?.size ?: 0,
            sent,
            failed,
            skipped,
        )
        updateOverlay()
    }

    private fun showOverlay() {
        if (overlayView != null) return
        try {
            overlayView = ProgressOverlayView.show(this, currentState())
        } catch (_: Exception) {
        }
    }

    private fun updateOverlay() {
        overlayView?.update(currentState())
    }

    private fun hideOverlay() {
        overlayView?.let { view ->
            try {
                (getSystemService(Context.WINDOW_SERVICE) as WindowManager).removeView(view)
            } catch (_: Exception) {
            }
        }
        overlayView = null
    }

    private fun relaunchApp() {
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                job?.campaignId?.let { cid ->
                    putExtra("campaignId", cid)
                }
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
            }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    // ---- Helpers ----

    private fun whatsAppPackage(): String? = whatsAppPackage(this)

    private fun normalizePhone(raw: String): String = normalizePhoneUtil(raw)

    private fun isWhatsAppWindow(packageName: String?): Boolean =
        packageName?.startsWith("com.whatsapp") == true

    private fun resolveMessage(template: String, contact: WaContact): String {
        var result = template
        val nameRegex = Regex("""\{\{\s*name\s*\}\}|\{\s*name\s*\}""", RegexOption.IGNORE_CASE)
        result = nameRegex.replace(result) { contact.name.trim() }

        val phoneRegex = Regex("""\{\{\s*(?:number|phone)\s*\}\}|\{\s*(?:number|phone)\s*\}""", RegexOption.IGNORE_CASE)
        result = phoneRegex.replace(result) { contact.phone.trim() }

        contact.extraFields.forEach { (key, value) ->
            if (key.isNotBlank()) {
                val escapedKey = Regex.escape(key.trim())
                val dynamicRegex = Regex("""\{\{\s*$escapedKey\s*\}\}|\{\s*$escapedKey\s*\}""", RegexOption.IGNORE_CASE)
                result = dynamicRegex.replace(result) { value.trim() }
            }
        }
        return result
    }

    private fun isInsideChat(root: AccessibilityNodeInfo): Boolean {
        return findChatInput(root) != null || findSendButton(root) != null || findCaptionInput(root) != null
    }

    private fun dismissSearchModeIfActive(root: AccessibilityNodeInfo) {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            val vid = node.viewIdResourceName?.lowercase() ?: ""
            if (vid.contains("search_back") || vid.contains("search_close") || vid.contains("clear_search")) {
                performClickOnNearestClickable(node)
                return
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
    }

    private fun relaunchChatIntent(j: WaJob, contact: WaContact) {
        try {
            val pkg = whatsAppPackage() ?: return
            val phone = normalizePhone(contact.phone)
            if (phone.isEmpty()) return
            val message = resolveMessage(j.message, contact)
            val intent = buildChatIntent(j, pkg, phone, message).apply {
                setPackage(pkg)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    private fun detectAndDismissWhatsAppDialog(root: AccessibilityNodeInfo): Boolean =
        dismissDialogMatchingPhrases(
            root,
            listOf(
                "isn't on whatsapp",
                "is not on whatsapp",
                "not on whatsapp",
                "shared via url is invalid",
                "url is invalid",
                "couldn't find contact",
                "não está no whatsapp",
                "não é cadastrado",
                "no está en whatsapp",
                "pas sur whatsapp",
                "nicht auf whatsapp",
            ),
        )

    private fun detectAndDismissMediaErrorDialog(root: AccessibilityNodeInfo): Boolean =
        dismissDialogMatchingPhrases(
            root,
            listOf(
                "can't send",
                "cannot send",
                "couldn't send",
                "too large",
                "file format is not supported",
                "not supported",
                "unsupported",
                "failed to process",
            ),
        )

    private fun dismissDialogMatchingPhrases(
        root: AccessibilityNodeInfo,
        phrases: List<String>,
    ): Boolean {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var dialogDetected = false
        var okButton: AccessibilityNodeInfo? = null

        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            val vid = node.viewIdResourceName?.lowercase() ?: ""
            val text = node.text?.toString()?.lowercase() ?: ""
            val desc = node.contentDescription?.toString()?.lowercase() ?: ""

            if (text.isNotEmpty() && phrases.any { text.contains(it) }) {
                dialogDetected = true
            }

            if (vid.endsWith("/button1") || vid.endsWith("/button2") || vid.contains("id/ok") || vid.endsWith("/close")) {
                okButton = node
            } else if (text == "ok" || text == "dismiss" || text == "cancel" || desc == "ok") {
                okButton = node
            }

            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }

        if (dialogDetected) {
            if (okButton != null) {
                performClickOnNearestClickable(okButton)
            } else {
                performGlobalAction(GLOBAL_ACTION_BACK)
            }
            return true
        }
        return false
    }

    private fun populateCaptionIfPresent(root: AccessibilityNodeInfo, message: String): Boolean {
        if (message.isEmpty()) return false
        val captionNode = findCaptionInput(root) ?: return false
        val currentText = captionNode.text?.toString() ?: ""
        if (currentText == message) {
            return true
        }
        val arguments = Bundle().apply {
            putCharSequence(
                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                message,
            )
        }
        return captionNode.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, arguments)
    }

    private fun findCaptionInput(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            val vid = node.viewIdResourceName?.lowercase() ?: ""
            val cls = node.className?.toString() ?: ""
            val hint = node.hintText?.toString()?.lowercase() ?: ""
            val desc = node.contentDescription?.toString()?.lowercase() ?: ""

            if (!vid.contains("search") && !hint.contains("search") && !desc.contains("search")) {
                if (cls.contains("EditText") || node.isEditable) {
                    if (vid.contains("caption") || hint.contains("caption") || desc.contains("caption")) {
                        return node
                    }
                }
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
        return null
    }

    private fun populateChatInputIfEmpty(root: AccessibilityNodeInfo, message: String): Boolean {
        if (message.isEmpty()) return false
        val inputNode = findChatInput(root) ?: return false
        val currentText = inputNode.text?.toString() ?: ""
        if (currentText.isNotEmpty()) {
            return true
        }
        val arguments = Bundle().apply {
            putCharSequence(
                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                message,
            )
        }
        return inputNode.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, arguments)
    }

    private fun findChatInput(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            val vid = node.viewIdResourceName?.lowercase() ?: ""
            val cls = node.className?.toString() ?: ""
            val hint = node.hintText?.toString()?.lowercase() ?: ""
            val desc = node.contentDescription?.toString()?.lowercase() ?: ""

            // Do NOT match search bars or filters!
            if (!vid.contains("search") && !vid.contains("filter") &&
                !hint.contains("search") && !desc.contains("search")) {
                if (cls.contains("EditText") || node.isEditable) {
                    if (vid.endsWith("/entry") || vid.contains("id/entry") || vid.contains("conversation_text_entry")) {
                        return node
                    }
                }
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
        return null
    }

    private fun findSendButton(root: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var bestNode: AccessibilityNodeInfo? = null
        var bestScore = -1

        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }

            if (!node.isVisibleToUser) continue

            val vid = node.viewIdResourceName?.lowercase() ?: ""
            val desc = node.contentDescription?.toString()?.trim()?.lowercase() ?: ""

            // Exclude voice/mic buttons and non-send media-composer toggles (GIF, HD quality, View Once, caption, etc.)
            val isExcluded = desc.contains("voice") || desc.contains("mic") ||
                desc.contains("audio") || desc.contains("record") ||
                desc.contains("once") || desc.contains("gif") ||
                desc.contains("quality") || desc.contains("hd") ||
                vid.contains("view_once") || vid.contains("once") ||
                vid.contains("gif") || vid.contains("quality") ||
                vid.contains("caption") || vid.contains("trim") ||
                vid.contains("crop") || vid.contains("doodle") ||
                vid.contains("sticker") || vid.contains("count") ||
                vid.contains("badge") || vid.contains("tooltip") ||
                vid.contains("hint")
            if (isExcluded) continue

            val exactSendId = vid.endsWith("/send") ||
                vid.endsWith("/send_button") ||
                vid.endsWith("/send_media_btn") ||
                vid.endsWith("/caption_send")
            val exactSendDesc = desc.isNotEmpty() && SEND_LABELS.any { desc == it }
            val fuzzySendDesc = desc.isNotEmpty() && SEND_LABELS.any { desc.contains(it) }
            val fuzzySendId = vid.contains("id/send")
            val clickable = isNodeOrParentClickable(node)

            val score = when {
                exactSendId && node.isEnabled && clickable -> 5
                exactSendDesc && node.isEnabled && clickable -> 4
                exactSendId -> 3
                fuzzySendDesc && node.isEnabled && clickable -> 2
                fuzzySendId && clickable -> 1
                else -> -1
            }

            if (score > bestScore) {
                bestScore = score
                bestNode = node
            }
        }
        return bestNode
    }

    private fun isNodeOrParentClickable(node: AccessibilityNodeInfo): Boolean {
        var current: AccessibilityNodeInfo? = node
        var depth = 0
        while (current != null && depth < 4) {
            if (current.isClickable) return true
            current = current.parent
            depth++
        }
        return false
    }

    private fun performClickOnNearestClickable(
        node: AccessibilityNodeInfo,
    ): Boolean {
        var current: AccessibilityNodeInfo? = node
        while (current != null) {
            if (current.isClickable && current.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                return true
            }
            current = current.parent
        }
        return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
    }
}
