package app.floodedstream.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import app.floodedstream.data.SourceSettings
import app.floodedstream.data.SourceSettings.Mode

/** Xtream Codes login or M3U playlist URL. Shared by phone and TV (on TV, OK on a field opens the on-screen keyboard). */
@Composable
fun SetupScreen(
    initial: SourceSettings,
    onSave: (SourceSettings) -> Unit,
    onCancel: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    var mode by rememberSaveable { mutableStateOf(initial.mode) }
    var server by rememberSaveable { mutableStateOf(initial.server) }
    var username by rememberSaveable { mutableStateOf(initial.username) }
    var password by rememberSaveable { mutableStateOf(initial.password) }
    var playlistUrl by rememberSaveable { mutableStateOf(initial.playlistUrl) }
    var guideUrl by rememberSaveable { mutableStateOf(initial.guideUrl) }

    val result = SourceSettings(mode, server, username, password, playlistUrl, guideUrl)

    Column(
        modifier.verticalScroll(rememberScrollState()).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Settings", style = MaterialTheme.typography.headlineMedium)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(selected = mode == Mode.Xtream, onClick = { mode = Mode.Xtream }, label = { Text("Xtream Codes login") })
            FilterChip(selected = mode == Mode.Playlist, onClick = { mode = Mode.Playlist }, label = { Text("M3U playlist") })
        }

        val field = Modifier.fillMaxWidth()
        when (mode) {
            Mode.Xtream -> {
                OutlinedTextField(server, { server = it }, field, label = { Text("Server (http://host:port)") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri))
                OutlinedTextField(username, { username = it }, field, label = { Text("Username") }, singleLine = true)
                OutlinedTextField(password, { password = it }, field, label = { Text("Password") }, singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
            }
            Mode.Playlist -> {
                OutlinedTextField(playlistUrl, { playlistUrl = it }, field, label = { Text("Playlist URL") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri))
            }
        }
        OutlinedTextField(guideUrl, { guideUrl = it }, field, singleLine = true,
            label = { Text(if (mode == Mode.Xtream) "TV guide URL (optional, the login's guide is used)" else "TV guide (XMLTV) URL, optional") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri))

        Text(
            "Flooded Stream is a player: it comes with no channels. Use the login or playlist your provider gave you.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(onClick = { onSave(result) }, enabled = result.isConfigured) { Text("Load") }
            if (onCancel != null) OutlinedButton(onClick = onCancel) { Text("Cancel") }
        }
    }
}
