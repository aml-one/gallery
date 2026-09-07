/// Fade the Recents grid out, jump to offset 0, fade back in.
/// Both fades together must stay under one second.
const kJumpTopFade = Duration(milliseconds: 220);

bool shouldJumpToTop(double offset, {double threshold = 24}) =>
    offset > threshold;
