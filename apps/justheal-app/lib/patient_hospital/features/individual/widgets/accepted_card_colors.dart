import 'package:flutter/material.dart';

/// Text colours on the accepted caregiver card's green. They were white; black reads better on the light
/// green. To go back to white, change just these three (the card and its activity log both use them).
const Color kOnAcceptedText = kGreenTextChange1 ? kGreenText : Colors.black; // was Colors.white
const Color kOnAcceptedMuted = kGreenTextChange1 ? kGreenText : Colors.black54; // was Colors.white70
const Color kOnAcceptedFaint = Colors.black26; // was Colors.white38 / white at 30%

/// Blue for the tappable things on the accepted card: phone number, View Profile, Edit salary and start date.
const Color kAcceptedLink = Color(0xFF0D47A1);

/// The accepted caregiver card's green: the Rate Card green (`AppColors.success`) mixed about 70% toward
/// white — a soft, light green with black text on it (white text read poorly; see accepted_card_colors.dart).
const Color kAcceptedGreen = Color(0xFFB7E8C8);

// ── Change 1: green text on the job requirement page ─────────────────────────────────────────────────
// ROLLED BACK (currently false). To re-apply change 1 set this to true; to roll back set to false (text goes back to the old colours everywhere it is used) — nothing else needed.
const bool kGreenTextChange1 = false;

/// The dark green used for text on the job requirement page (readable on white and on the light green card).
const Color kGreenText = Color(0xFF14612F);

/// Text colours the page uses: green while change 1 is on, the old grey/near-black otherwise.
const Color kPageText = kGreenTextChange1 ? kGreenText : Color(0xFF111827); // was AppColors.textPrimary
const Color kPageMutedText = kGreenTextChange1 ? kGreenText : Color(0xFF6B7280); // was AppColors.textSecondary
