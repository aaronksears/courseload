package com.aaronksears.courseload.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.aaronksears.courseload.Prefs
import com.aaronksears.courseload.ServerAddress
import com.aaronksears.courseload.Session
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The first screen. One sign-in covers the web pages and the recorder, and lasts a year. */
@Composable fun SignIn(suggested: String?, onRequest: (String) -> Unit) {
    var server by remember(suggested) { mutableStateOf(suggested ?: Prefs.text("server") ?: "") }
    var username by remember { mutableStateOf(Prefs.text("username") ?: "") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val ready = !busy && server.isNotBlank() && username.isNotBlank() && password.isNotEmpty()

    fun submit() {
        if (!ready) return
        focus.clearFocus()
        val address = ServerAddress.parse(server).getOrElse { error = it.message; return }
        busy = true
        error = null
        scope.launch {
            try {
                withContext(Dispatchers.IO) { Session.signIn(address, username.trim(), password) }
            } catch (e: Exception) {
                error = e.message
            }
            busy = false
        }
    }

    Box(Modifier.fillMaxSize().background(pal.paper).safeDrawingPadding(), contentAlignment = Alignment.Center) {
        Column(Modifier.verticalScroll(rememberScrollState()).widthIn(max = 460.dp).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            AppMark(64.dp)
            Title("CourseLoad", 38)
            Small("Sign in with the same account you use on the web.", align = TextAlign.Center)
            Card {
                val next = KeyboardActions { focus.moveFocus(androidx.compose.ui.focus.FocusDirection.Down) }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Label("Your CourseLoad address")
                    Field(server, { server = it }, "homework.example.com",
                        keyboard = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Uri, ImeAction.Next), actions = next)
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Label("Username")
                    Field(username, { username = it }, "Your username", Modifier.semantics { contentType = ContentType.Username },
                        KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Text, ImeAction.Next), next)
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Label("Password")
                    Field(password, { password = it }, "Your password", Modifier.semantics { contentType = ContentType.Password },
                        KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Password, ImeAction.Go), KeyboardActions { submit() }, PasswordVisualTransformation())
                }
                error?.let { Problem(it) }
                Btn(if (busy) "Signing in…" else "Sign in", modifier = Modifier.fillMaxWidth(), enabled = ready) { submit() }
            }
            Small("New here?")
            Btn("Request an account", look = Look.GHOST, modifier = Modifier.fillMaxWidth()) {
                ServerAddress.parse(server).fold({ error = null; onRequest(it) }, { error = it.message })
            }
        }
    }
}
