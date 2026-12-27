import HQHookKit

// hq-hook: called by the claude CLI for every hook event. It reads the hook JSON from stdin, asks HQ's listener
// (a private Unix socket) for the decision, and prints it. It denies on every error.
HookMain.main()
