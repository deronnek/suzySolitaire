package net.dseelig.suzesolitaire.game

import kotlin.random.Random

// How New Game deals: any shuffle, or one of a list of deals that can be won
enum class Dealing(val title: String, val detail: String) {
    Random("Totally Random", "Any shuffle of the cards"),
    Theory("Winnable in Theory", "Could be won by someone who saw every card"),
    Cunning("Winnable with Cunning", "Won by a player who never peeked");

    // The raw resource to deal from in variant, in Klondike dealing draw cards at a time.  Only Suze and Klondike have
    // lists.
    fun list(variant: Variant, draw: Int): String? = when {
        this == Random || !offered(variant) -> null
        variant == Variant.Suze -> name.lowercase()
        else -> "klondike${if (draw == 3) 3 else 1}_${name.lowercase()}"
    }

    companion object {
        // Whether variant can deal from a list
        fun offered(variant: Variant) = variant == Variant.Suze || variant == Variant.Klondike
    }
}

// Deals that can be won, for Dealing other than Random: the ones scripts/winnable-deals.py won, knowing every card for
// Theory, or playing as a player could, without peeking at covered cards or taking moves back, for Cunning.  One per
// line as 52 letters, each a card id (A-Z then a-z) in the order Table.deal, or for Klondike Table.klondike, takes them.
// Each is dealt with its suits swapped about at random, keeping each card's color matched with the others, and in Suze
// its ranks turned round by a random amount too.  Neither changes which moves can be made: in Suze the upper stacks
// start from whatever rank is dealt and a King sits below an Ace, so each line gives 104 different-looking games that
// can all be won.  Klondike always builds up from an Ace, so it only swaps suits, for 8.
class WinnableDeals(private val lines: List<String>, private val turnsRanks: Boolean = true) {
    val count: Int get() = lines.size

    fun shuffled(random: Random): List<Card> =
        variant(lines.random(random), if (turnsRanks) random.nextInt(13) else 0, random.nextInt(8))

    companion object {
        const val LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

        fun parse(text: String, turnsRanks: Boolean = true) = WinnableDeals(text.lines().filter { it.isNotBlank() }, turnsRanks)

        fun decode(line: String): List<Card> = line.map { Card(LETTERS.indexOf(it)) }

        // The deal on line with every rank shift higher (round from King to Ace) and its suits swapped as swap says: bit
        // 0 swaps Clubs and Spades, bit 1 Diamonds and Hearts, and bit 2 the black suits for the red
        fun variant(line: String, shift: Int, swap: Int): List<Card> = decode(line).map { relabel(it, shift, swap) }

        fun relabel(card: Card, shift: Int, swap: Int): Card {
            val bySuit = listOf(listOf(Suit.Clubs, Suit.Spades), listOf(Suit.Diamonds, Suit.Hearts))
            val color = if (card.isRed) 1 else 0
            val place = bySuit[color].indexOf(card.suit) xor (swap shr color and 1)
            val suit = bySuit[color xor (swap shr 2 and 1)][place]
            return Card.of((card.rank - 1 + shift) % 13 + 1, suit)
        }
    }
}
