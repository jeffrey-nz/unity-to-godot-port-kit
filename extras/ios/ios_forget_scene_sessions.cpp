// Append this file to the dummy.cpp of the Xcode project Godot exports for iOS (see the README,
// "The iOS launch fix").
//
// WHY. A Unity build runs a UIKit scene and leaves its scene session in
// Library/Saved Application State. Godot 4.6 boots as a SwiftUI App whose scene delegate is chosen
// only when a NEW session connects, so a session inherited from the Unity build is restored with
// no delegate: the process lives, no window is ever made, and the player stares at the launch
// screen forever. A fresh install, or the same build under another bundle id, starts at once.
// Godot never restores UI state, so forgetting the sessions before UIKit reads them costs nothing.
#include <ftw.h>
#include <stdio.h>
#include <stdlib.h>
#include <string>

static int godot_forget_one(const char *p_path, const struct stat *, int, struct FTW *) {
	remove(p_path);
	return 0;
}

__attribute__((constructor)) static void godot_forget_scene_sessions() {
	const char *home = getenv("HOME"); // the app's data container
	if (home) {
		std::string dir = std::string(home) + "/Library/Saved Application State";
		nftw(dir.c_str(), godot_forget_one, 8, FTW_DEPTH | FTW_PHYS);
	}
}
