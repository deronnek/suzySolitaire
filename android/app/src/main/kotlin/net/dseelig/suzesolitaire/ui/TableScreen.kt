package net.dseelig.suzesolitaire.ui

import android.animation.ValueAnimator
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.AnimationVector2D
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.dseelig.suzesolitaire.GameViewModel
import net.dseelig.suzesolitaire.game.Card
import net.dseelig.suzesolitaire.game.Pile
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Variant

// How long cards take to slide to a new place, as on iOS
const val SLIDE_MS = 200
// How long a card dealt off the deck, or turned back into it, takes to slide and turn over, as on iOS
const val DEAL_MS = 300
// How long each card takes to go up as a won game finishes itself or by Auto Moves, as on iOS
const val FINISH_SLIDE_MS = 450L
// How long each card of a FreeCell run takes to go from place to place as the run passes through the free cells, as on iOS
const val PASSAGE_STEP_MS = 115

// The card being dragged, and the cards on top of it, from where they were picked up
private data class Drag(val from: Spot, val index: Int, val offset: Offset, val target: Spot?)

// Shrinks the distance a card let go after a drag carries to nothing, then lets it go
private suspend fun settle(release: MutableMap<Card, Animatable<Offset, *>>, card: Card, carried: Animatable<Offset, *>) {
    carried.animateTo(Offset.Zero, tween(SLIDE_MS, easing = LinearOutSlowInEasing))
    if (release[card] === carried) {
        release.remove(card)
    }
}

@Composable
fun TableScreen(vm: GameViewModel, onHowToPlay: () -> Unit, onStats: () -> Unit, onChooseCardBack: () -> Unit) {
    val colors = LocalTableColors.current
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val safe = WindowInsets.safeDrawing
    // The press that put the spread-out deal back, which the table then ignores
    val closingPress = remember { mutableStateOf<PointerId?>(null) }
    BoxWithConstraints(Modifier
        .fillMaxSize()
        .background(colors.felt)
        // Sees every touch before the cards and controls do, without taking it from them, and puts a spread-out deal back
        .pointerInput(Unit) {
            awaitPointerEventScope {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    vm.touched()
                    if (event.type == PointerEventType.Press && vm.closeDeal()) {
                        closingPress.value = event.changes.firstOrNull { it.pressed }?.id
                    }
                }
            }
        }) {
        val insets = with(density) {
            Insets(safe.getLeft(this, direction).toDp().value, safe.getTop(this).toDp().value,
                safe.getRight(this, direction).toDp().value, safe.getBottom(this).toDp().value)
        }
        val variant = vm.game.table.variant
        val bareTop = vm.cardFaces.bareTop
        val layout = remember(maxWidth, maxHeight, insets, variant, density, bareTop) {
            TableLayout(maxWidth.value, maxHeight.value, insets, variant, density.density, bareTop)
        }
        Table(vm, layout, closingPress)
        Controls(vm, layout, onHowToPlay, onStats, onChooseCardBack)
        StackSemantics(vm, layout)
    }
}

@Composable
private fun Table(vm: GameViewModel, layout: TableLayout, closingPress: MutableState<PointerId?>) {
    val colors = LocalTableColors.current
    val density = LocalDensity.current
    val view = LocalView.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    var drag by remember { mutableStateOf<Drag?>(null) }
    val game = vm.game

    // The card art, drawn at the size it's shown.  The last set stays up while a new size or set is drawn.
    val widthPx = with(density) { layout.cardWidth.dp.roundToPx() }
    val cardFaces = vm.cardFaces
    var faces by remember { mutableStateOf<CardArt.Faces?>(null) }
    LaunchedEffect(widthPx, cardFaces, vm.cardBackVersion) {
        faces = withContext(Dispatchers.Default) {
            CardArt.decode(resources, max(widthPx, 1), cardFaces, vm.customBackFile.takeIf { vm.hasCustomBack })
        }
    }

    val placed = if (game.won) Placement.victory(game.table, layout) else Placement.place(game.table, layout, drag?.let { it.from to it.index }, spread = vm.dealSpread)
    // The corners of the faces showing, which the backs, outlines and shadows follow
    val cornerFraction = cardFaces.cornerFraction
    val corner = RoundedCornerShape((layout.cardWidth * cornerFraction).dp)

    // Outlines of the stacks' spots, under the cards, so they show when the cards move off them.  Klondike and FreeCell's
    // upper stacks are marked with an A, where the Aces go, so they're told apart from the free cells.
    if (!game.won) {
        val aces = game.table.variant == Variant.Klondike || game.table.variant == Variant.FreeCell
        for (spot in game.table.spots) {
            val box = layout.outline(spot)
            Box(Modifier
                .offset(box.left.dp, box.top.dp)
                .size(box.width.dp, box.height.dp)
                .border(2.dp, colors.outline, corner),
                contentAlignment = Alignment.Center) {
                if (aces && spot.pile == Pile.Upper) {
                    BasicText("A", style = TextStyle(fontFamily = ScoreFont, fontSize = with(density) { (box.width * 0.5f).dp.toSp() },
                                                     color = colors.outline.copy(alpha = colors.outline.alpha * 0.6f)))
                }
            }
        }
    }

    // Each card slides from where it was to where it goes.  Cards that were let go after a drag also carry the distance
    // they were dragged, shrinking to nothing as they slide, so they set off from where they were dropped.  When the
    // window changes size, they jump to their new places instead.
    val release = remember { mutableStateMapOf<Card, Animatable<Offset, *>>() }
    var laidOut by remember { mutableStateOf(layout) }
    val resized = laidOut != layout
    SideEffect { laidOut = layout }
    // Where each card was, to tell a deal or a turn of the deal back over, whose cards slide for DEAL_MS, from other moves
    val lastSpots = remember { HashMap<Card, Spot>() }
    val dealing = placed.any { p -> lastSpots[p.card]?.let { (it.pile == Pile.Deck) != (p.spot.pile == Pile.Deck) } == true }
    val slideMs = if (dealing) DEAL_MS else SLIDE_MS
    SideEffect {
        lastSpots.clear()
        placed.forEach { lastSpots[it.card] = it.spot }
    }
    val wiggle = remember { Animatable(0f) }
    LaunchedEffect(vm.hint?.serial) {
        if (vm.hint != null) {
            wiggle.snapTo(0f)
            wiggle.animateTo(0f, keyframes {
                durationMillis = 600
                -4f at 85
                4f at 170
                -4f at 255
                4f at 340
                -2f at 425
            })
        }
    }
    // A tick as each card goes up by itself
    val cardsUp = game.table.upper.sumOf { it.size }
    LaunchedEffect(cardsUp) {
        if (vm.finishing || vm.autoMoving) {
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
    }
    // Where each card is at each step of a FreeCell run going through the free cells, while the table is where it goes
    val passage = vm.passage?.takeIf { it.tables.last() == game.table }
    val passing = remember(passage, layout) {
        passage?.tables?.map { table -> Placement.place(table, layout).associate { it.card to Offset(it.box.left, it.box.top) } }
    }
    val hinted = vm.hint?.cards.orEmpty().toSet()
    val draggedCards = drag?.let { d -> game.table.cards(d.from).drop(d.index).toSet() }.orEmpty()
    val selected = vm.selection?.let { (spot, index) -> game.table.cards(spot).drop(index).toSet() }.orEmpty()

    // Each card's slide and turn, so a card covered by cards dealt over it can see where they are (see Covering)
    val anims = remember { HashMap<Card, Animatable<Offset, AnimationVector2D>>() }
    val turns = remember { HashMap<Card, Animatable<Float, AnimationVector1D>>() }
    // Keyed by card, so each card keeps its slide as it moves between stacks
    for (p in placed) key(p.card.id) {
        val target = Offset(p.box.left, p.box.top)
        val anim = remember { Animatable(target, Offset.VectorConverter) }
        anims[p.card] = anim
        // A card dealt off the deck, or turned back into it, turns over as it goes, about its upright middle, as a card is
        // turned over by hand: from 180 degrees, showing the side it showed before, to 0
        val inDeck = p.spot.pile == Pile.Deck
        var wasInDeck by remember { mutableStateOf(inDeck) }
        val dealt = inDeck != wasInDeck
        val turn = remember { Animatable(0f) }
        turns[p.card] = turn
        LaunchedEffect(inDeck) {
            if (inDeck != wasInDeck) {
                wasInDeck = inDeck
                if (!resized && ValueAnimator.areAnimatorsEnabled()) {
                    turn.snapTo(180f)
                    turn.animateTo(0f, tween(DEAL_MS, easing = FastOutSlowInEasing))
                }
            }
        }
        LaunchedEffect(p.card, target) {
            if (resized) {
                anim.snapTo(target)
            }
            else if (anim.targetValue != target) {
                // The cards going up by themselves take longer, so each can be seen going.  A card let go here slides
                // on from where it was dropped, keeping pace with the distance it carries as that shrinks.
                val path = passing?.mapNotNull { it[p.card] }
                if (path != null && path.last() == target) {
                    // A card of a FreeCell run is back in its column at once, if it was dropped, then goes through the
                    // free cells and empty columns one step at a time, waiting while the other cards go
                    release.remove(p.card)
                    for (point in path) {
                        if (point != anim.value) {
                            anim.animateTo(point, tween(PASSAGE_STEP_MS, easing = FastOutSlowInEasing))
                        }
                        else {
                            delay(PASSAGE_STEP_MS.toLong())
                        }
                    }
                }
                else {
                    release[p.card]?.let { carried -> launch { settle(release, p.card, carried) } }
                    anim.animateTo(target, if ((vm.finishing || vm.autoMoving) && p.spot.pile == Pile.Upper && p.card !in release) tween(FINISH_SLIDE_MS.toInt(), easing = FastOutSlowInEasing)
                                           else tween(if (dealt) DEAL_MS else SLIDE_MS, easing = LinearOutSlowInEasing))
                }
            }
        }
        val dragging = p.card in draggedCards
        val offset = if (dragging) drag!!.offset else release[p.card]?.value ?: Offset.Zero
        // The deck's cards under its top one show their bare paper edges.  One uncovered, as the one over it is taken,
        // shows at once.
        val blank by animateFloatAsState(if (p.covered && inDeck) 1f else 0f, snap(), label = "blank")
        // A card covered by cards dealt over it keeps its face while they slide over it, as a card does, but goes blank
        // where they've passed over it, as they pass, so what peeks out from under them is blank by the time they land
        // (only one covered just now: one covered already stays blank as more cards come)
        val cover = remember { Covering.State(p.covered) }
        cover.update(p.covered)
        val coveredBy = if (p.covered && !inDeck) placed.filter { it.spot == p.spot && it.index > p.index } else emptyList()
        // A card that stays put while cards slide over it, such as the deal's top card as more are dealt onto it, keeps
        // the shadow it cast until they land, blending out over the end of their slide so it's gone the moment they're
        // down.  A shadow that appears, as a card is uncovered, shows at once, as the card leaving lets the light in.
        val casts = p.shadowed || dragging
        val moving = anim.isRunning || anim.targetValue != target
        val shadow by animateFloatAsState(if (casts) 1f else 0f,
            if (casts || moving || resized) snap() else keyframes { durationMillis = slideMs; 1f at slideMs * 6 / 10 }, label = "shadow")
        val faceArt = faces
        // Until it's edge on, a card being turned over shows the side it showed before: its back as it leaves the deck,
        // its face as it goes back
        // (from the moment it's dealt, before the turn gets going)
        val turned = if (dealt) 180f else turn.value
        val before = turned > 90f
        val image = when {
            faceArt == null -> null
            before -> if (inDeck) faceArt.faces[p.card.face] else faceArt.back
            p.faceUp -> faceArt.faces[p.card.face]
            else -> faceArt.back
        }
        val shake = if (p.card in hinted || (vm.hint?.deck == true && p.spot.pile == Pile.Deck && p.index == game.table.deck.lastIndex)) wiggle.value else 0f
        Box(Modifier
            .offset { (anim.value + offset).let { IntOffset(it.x.dp.roundToPx(), it.y.dp.roundToPx()) } }
            .size(p.box.width.dp, p.box.height.dp)
            // Moving cards pass over the rest, but for the deck's cards settling into its thinner layers, which would
            // come over its top card.  The deal turned back over keeps its order until its cards come round.
            .zIndex(if (dragging) 10_000f + p.index else if (anim.isRunning && (!inDeck || turn.isRunning)) 5_000f + p.z - (if (inDeck && before) 2f * p.index else 0f) else p.z)
            .graphicsLayer {
                rotationZ = shake
                rotationY = if (before) 180f - turned else -turned
                cameraDistance = 12 * this.density
            }
            .then(if (shadow > 0f) Modifier.dropShadow(corner, Shadow(radius = 3.dp, color = Color.Black.copy(alpha = 0.35f * shadow))) else Modifier)
            .clip(corner)
            .background(cardFaces.paper)
            // A deck's layers are outlined as thinly as the screen can show, and fainter
            .then(if (p.layer) Modifier.border(with(density) { 1.toDp() }, Color.Black.copy(alpha = 0.3f), corner)
                  else Modifier.border(0.5.dp, Color.Black.copy(alpha = if (p.overLayers) 0.35f else 0.8f), corner))
            .then(if (p.card in selected) Modifier.border(3.dp, colors.dropHighlight, corner) else Modifier)
            .clearAndSetSemantics {}) {
            if (image != null) {
                Image(image, contentDescription = null, contentScale = ContentScale.FillBounds, modifier = Modifier.fillMaxSize())
            }
            // Nor while it's turning: a card going back into the deck shows its face, then its back, until it lands
            if (blank > 0f && !(dealt || turn.isRunning)) {
                Box(Modifier.fillMaxSize().graphicsLayer { alpha = blank }.background(cardFaces.paper))
            }
            if (coveredBy.isNotEmpty() && !before) {
                Box(Modifier.fillMaxSize().drawBehind {
                    val paper = cardFaces.paper
                    if (!cover.whole && Covering.sweep(cover.swept, cover.from, anim.value + offset, coveredBy, anims, turns, this.density)) {
                        clipPath(cover.swept) { drawRect(paper) }
                    }
                    else {
                        cover.whole = true
                        drawRect(paper)
                    }
                })
            }
        }
    }

    // Where the dragged card would land, when Highlight Drop Spot is on
    val target = drag?.target
    if (target != null && vm.highlightsDrops) {
        val cards = game.table.cards(target)
        val box = if (cards.isEmpty()) layout.outline(target) else layout.cardBox(target, cards.lastIndex, cards.size, game.table.hiddenIn(target))
        Box(Modifier
            .offset((box.left - 2).dp, (box.top - 2).dp)
            .size((box.width + 4).dp, (box.height + 4).dp)
            .zIndex(9_999f)
            .border(2.5.dp, colors.dropHighlight, RoundedCornerShape((layout.cardWidth * cornerFraction + 2).dp)))
    }

    // Touches: drag a card or run to move it, double-tap a card to send it up, and tap the deck or anywhere off the
    // cards to deal.  A second finger is ignored while one is down.
    val currentPlaced by rememberUpdatedState(placed)
    val currentLayout by rememberUpdatedState(layout)
    val doubleTapMs = LocalViewConfiguration.current.doubleTapTimeoutMillis
    var lastTap by remember { mutableStateOf<Pair<Card, Long>?>(null) }
    // Counts presses, so a tap on the deal only spreads it out if no other touch follows within a double tap's time
    var presses by remember { mutableIntStateOf(0) }
    Box(Modifier
        .fillMaxSize()
        .zIndex(-1f)
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                presses += 1
                if (down.id == closingPress.value) {
                    closingPress.value = null
                    return@awaitEachGesture
                }
                if (vm.game.won || vm.finishing) {
                    return@awaitEachGesture
                }
                val start = Offset(down.position.x.toDp().value, down.position.y.toDp().value)
                val hit = currentPlaced.filter { it.box.contains(start.x, start.y) }.maxByOrNull { it.z }
                val table = vm.game.table
                // Cards under the top of the blind and deal can't be played, nor face-down cards, and the deck only deals
                val canPick = hit != null && hit.spot.pile != Pile.Deck && hit.faceUp &&
                    !((hit.spot.pile == Pile.Blind || hit.spot.pile == Pile.Deal) && hit.index != table.cards(hit.spot).lastIndex) &&
                    !(hit.spot.pile == Pile.Upper)
                if (canPick) {
                    view.performHapticFeedback(HapticFeedbackConstants.GESTURE_START)
                }
                var dragged = false
                var cancelled = false
                // Whether the press ever went further than a tap's slop from where it went down, even if it came back
                var strayed = false
                var upAt = down.uptimeMillis
                while (true) {
                    val event = awaitPointerEvent()
                    val change = event.changes.firstOrNull { it.id == down.id }
                    if (change == null) {
                        cancelled = true
                        break
                    }
                    if (!change.pressed) {
                        upAt = change.uptimeMillis
                        break
                    }
                    val delta = change.position - down.position
                    if (delta.getDistance() > viewConfiguration.touchSlop) {
                        strayed = true
                    }
                    if (!dragged && canPick && delta.getDistance() > viewConfiguration.touchSlop) {
                        dragged = true
                    }
                    if (dragged) {
                        vm.holding = true
                        change.consume()
                        val offset = Offset(delta.x.toDp().value, delta.y.toDp().value)
                        val target = dropTarget(vm, currentLayout, hit!!.spot, hit.index, offset)
                        if (target != drag?.target && target != null && vm.highlightsDrops) {
                            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        }
                        drag = Drag(hit.spot, hit.index, offset, target)
                    }
                }
                if (dragged) {
                    vm.holding = false
                    val d = drag
                    drag = null
                    if (d != null) {
                        // The cards slide on from where they were let go: to their new place, starting with the slide there
                        // (see the cards above) so they keep together even when the table is slow to redraw, or back where
                        // they were
                        val cards = vm.game.table.cards(d.from).drop(d.index)
                        val carried = cards.associateWith { Animatable(d.offset, Offset.VectorConverter) }
                        release.putAll(carried)
                        val moved = !cancelled && d.target != null && vm.move(d.from, d.index, d.target)
                        if (!moved) {
                            for ((card, offset) in carried) {
                                scope.launch { settle(release, card, offset) }
                            }
                        }
                        view.performHapticFeedback(if (moved) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.REJECT)
                    }
                    return@awaitEachGesture
                }
                if (cancelled) {
                    return@awaitEachGesture
                }
                // A tap.  One on Suze's deal spreads it out, once it's clear it isn't the first of a double tap putting its
                // top card up; not a press that pulled a card away and let it snap back, or one held down.
                val tap = !strayed && upAt - down.uptimeMillis < viewConfiguration.longPressTimeoutMillis
                if (tap && hit?.spot == Spot.Deal && table.variant == Variant.Suze && table.deal.size > 1) {
                    val press = presses
                    scope.launch {
                        delay(doubleTapMs)
                        if (presses == press) {
                            vm.spreadDeal()
                        }
                    }
                }
                when {
                    hit == null || hit.spot.pile == Pile.Deck -> {
                        lastTap = null
                        vm.deal()
                    }
                    canPick -> {
                        val now = down.uptimeMillis
                        val previous = lastTap
                        if (previous != null && previous.first == hit.card && now - previous.second < doubleTapMs &&
                            hit.index == vm.game.table.cards(hit.spot).lastIndex) {
                            lastTap = null
                            if (vm.putUp(hit.spot)) {
                                view.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
                            }
                        }
                        else {
                            lastTap = hit.card to now
                        }
                    }
                }
            }
        })
}

// The stack the dragged card would go to if dropped now: of the stacks that would take it, the one it overlaps most,
// counting a margin around each stack (a quarter of a card's width) so near misses still land.  The margin doesn't
// count when the card is squarely on another stack, so a card dropped on a stack that won't take it doesn't go next door.
private fun dropTarget(vm: GameViewModel, layout: TableLayout, from: Spot, index: Int, offset: Offset): Spot? {
    val table = vm.game.table
    val count = table.cards(from).size
    val start = layout.cardBox(from, index, count, table.hiddenIn(from))
    val dragged = Box(start.left + offset.x, start.top + offset.y, start.width, start.height)
    val reach = dragged.width * 0.25f
    val stacks = (table.upperSpots + table.lowerSpots + table.cellSpots).filter { it != from }
    val squarelyOn = stacks.firstOrNull { layout.stackBox(it, table.cards(it).size, table.hiddenIn(it)).contains(dragged.centerX, dragged.centerY) }
    var best: Spot? = null
    var bestArea = 0f
    for (target in stacks) {
        val margin = if (squarelyOn == null || squarelyOn == target) reach else 0f
        val area = layout.stackBox(target, table.cards(target).size, table.hiddenIn(target)).let { b ->
            val l = max(b.left - margin, dragged.left)
            val r = min(b.right + margin, dragged.right)
            val t = max(b.top - margin, dragged.top)
            val btm = min(b.bottom + margin, dragged.bottom)
            if (r > l && btm > t) (r - l) * (btm - t) else 0f
        }
        if (area > bestArea && vm.canMove(from, index, target)) {
            best = target
            bestArea = area
        }
    }
    return best
}
