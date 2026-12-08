#pragma once

@class UIViewController;

void sacred_ios_join_game(UIViewController* presenter, bool (^launch)(void));
void sacred_ios_stop_private_game();
