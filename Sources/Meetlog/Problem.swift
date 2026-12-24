enum Problem: String {
    case microphoneBlocked = """
        The microphone is blocked. Please allow Meetlog in System Settings > Privacy & Security > Microphone.
        """
    case microphoneFailed = """
        The microphone could not be recorded. Please check it in System Settings > Sound.
        """
    case othersFailed = """
        The sound of the other people could not be recorded. Please allow Meetlog in System Settings > \
        Privacy & Security > Screen & System Audio Recording.
        """
    case othersSilentSoFar = """
        No sound from the other people yet. If they are talking, please allow Meetlog in System Settings > \
        Privacy & Security > Screen & System Audio Recording.
        """
    case othersWereSilent = """
        No sound came from the other people. If they were talking, please allow Meetlog in System Settings > \
        Privacy & Security > Screen & System Audio Recording.
        """
    case recordingFailed = """
        The meeting could not be recorded in full. Please check that the disk has free space.
        """
    case liveTranscriptStopped = """
        The live transcript stopped. Meetlog writes the full transcript after the meeting.
        """
    case transcriptFailed = """
        A transcript could not be written. Please quit and reopen Meetlog to try again.
        """
    case audioKept = """
        The audio of a finished meeting was not deleted. Please quit and reopen Meetlog to try again.
        """
    case unreadableRecording = """
        An old recording could not be read. Please delete it from Library/Application Support/Meetlog/Recordings.
        """
}
