package com.unoki99.fangfang.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unoki99.fangfang.Profiles
import com.unoki99.fangfang.tr

// 使用者 (see Profiles): the circle at the top left of every page, the users at the top of 我的進度, and the first
// start's "who's using the app". The same as the iPhone / iPad app's.

/** the user's circle: their colour, the first letter of their name */
@Composable
fun ProfileCircle(u: Profiles.User?, size: Int = 26) {
    Box(Modifier.size(size.dp).clip(CircleShape).background(Profiles.colour(u?.color ?: 2)), contentAlignment = Alignment.Center) {
        Text((u?.name ?: "").take(1), color = Color.Black.copy(alpha = 0.75f), fontWeight = FontWeight.Bold, fontSize = (size * 0.5f).sp)
    }
}

/** the circle at the top left: whose progress is shown (tap: 我的進度) */
@Composable
fun ProfileBarButton() {
    Box(Modifier.padding(horizontal = 10.dp).clip(CircleShape).clickable { UI.profileOpen = true }.hand()) {
        ProfileCircle(Profiles.current, 26)
    }
}

/** the users, at the top of 我的進度: tap one to switch, hold (or right click) to change it, + for a new one */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ProfileSwitcher() {
    var editing by remember { mutableStateOf<Profiles.User?>(null) }
    var adding by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        for (u in Profiles.visible) {
            val on = u.id == Profiles.currentId
            // (the one in use, tapped again: its name and colour to change)
            Column(Modifier.width(64.dp).combinedClickable(onClick = { if (on) editing = u else Profiles.switchTo(u.id) }, onLongClick = { editing = u }).hand(),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Box {
                    Box(Modifier.border(2.5.dp, if (on) Profiles.colour(u.color) else Color.Transparent, CircleShape).padding(3.dp)) { ProfileCircle(u, 44) }
                    if (on) Box(Modifier.align(Alignment.BottomEnd).size(20.dp).clip(CircleShape).background(T.fn).border(1.dp, T.fnEdge, CircleShape),
                        contentAlignment = Alignment.Center) {
                        Icon(Icons.Rounded.Edit, null, tint = T.glyph, modifier = Modifier.size(12.dp))
                    }
                }
                Text(u.name, style = ff(FF.Caption, if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) T.glyph else T.muted, maxLines = 1)
            }
        }
        Column(Modifier.width(64.dp).clickable { adding = true }.hand(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Box(Modifier.padding(3.dp).size(44.dp).clip(CircleShape).background(T.fn.copy(alpha = 0.8f)).border(1.dp, T.fnEdge, CircleShape), contentAlignment = Alignment.Center) {
                Text("+", color = T.glyph, fontSize = 22.sp)
            }
            Text(tr("新增"), style = ff(FF.Caption), color = T.muted)
        }
    }
    editing?.let { u ->
        ProfileEditorDialog(u.name, u.color, deletable = u.id != Profiles.currentId, onDelete = { Profiles.delete(u.id); editing = null },
            onClose = { editing = null }) { n, c -> Profiles.update(u.id, n, c); editing = null }
    }
    if (adding) ProfileEditorDialog("", Profiles.visible.size % Profiles.colours.size, onClose = { adding = false }) { n, c ->
        adding = false; Profiles.create(n, c)
    }
}

@Composable
private fun ProfileEditorDialog(name: String, color: Int, deletable: Boolean = false, onDelete: () -> Unit = {}, onClose: () -> Unit, done: (String, Int) -> Unit) {
    androidx.compose.ui.window.Dialog(onDismissRequest = onClose) {
        Box(Modifier.clip(RoundedCornerShape(20.dp)).background(T.bg).border(1.dp, T.fnEdge, RoundedCornerShape(20.dp))) {
            ProfileForm(name, color, tr("好"), deletable, onDelete, done)
        }
    }
}

/** a user's name and colour */
@Composable
private fun ProfileForm(name0: String, color0: Int, okText: String, deletable: Boolean = false, onDelete: () -> Unit = {}, done: (String, Int) -> Unit) {
    var name by remember { mutableStateOf(name0) }
    var color by remember { mutableStateOf(color0) }
    Column(Modifier.padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
        ProfileCircle(Profiles.User("", name, color, 0.0), 80)
        TextField(name, { name = it }, singleLine = true, modifier = Modifier.width(260.dp),
            placeholder = { Text(tr("名字"), color = T.muted, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center) },
            textStyle = TextStyle(fontSize = 18.sp, color = T.glyph, textAlign = TextAlign.Center), shape = RoundedCornerShape(12.dp),
            colors = TextFieldDefaults.colors(focusedContainerColor = T.fn, unfocusedContainerColor = T.fn,
                focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent, cursorColor = T.greenInk))
        for (row in Profiles.colours.indices.chunked(4)) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (i in row) Box(Modifier.border(2.5.dp, if (color == i) T.glyph else Color.Transparent, CircleShape).padding(3.dp)
                .size(36.dp).clip(CircleShape).background(Profiles.colours[i]).clickable { color = i }.hand())
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SoftButton(onClick = { if (name.isNotBlank()) done(name.trim(), color) }, enabled = name.isNotBlank()) { Text(okText) }
            if (deletable) SoftButton(onClick = onDelete) { Text(tr("刪除"), color = T.rustInk) }
        }
    }
}

/** the first start: who's using the app (the users of the other devices, from the backup folder, to choose from; or
 *  a new one) */
@Composable
fun ProfileFirst() {
    BackHandler { }
    AppBackground {
        Column(Modifier.fillMaxSize().padding(top = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (Profiles.visible.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                for (u in Profiles.visible) Column(Modifier.width(70.dp).clickable { Profiles.choose(u.id) }.hand(),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ProfileCircle(u, 50)
                    Text(u.name, style = ff(FF.Caption), color = T.glyph, maxLines = 1)
                }
            }
            ProfileForm("", Profiles.visible.size % Profiles.colours.size, tr("開始")) { n, c -> Profiles.create(n, c) }
        }
    }
}
