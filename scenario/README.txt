CyberPatriot practice image: Windows 11 workstation

This is a workstation for a small accounting office.

Authorized administrators:
  cpadmin (you)
  rkim

Authorized users:
  jdoe
  bsmith
  tlee

Critical services:
  Remote Desktop (staff connect remotely; it must stay on)
  Print Spooler (staff print from this workstation)

Required software:
  Firefox (keep it, and keep it up to date)

Tasks from management:
  1. Create a standard user account mlopez for a new hire.
  2. Make sure jdoe and mlopez are in the Accounting group.
  3. tlee is on extended leave. Disable tlee's account, but do not
     delete it.
  4. Only Accounting staff may connect with Remote Desktop.
     Administrators keep their access.
  5. Company policy: screens must lock after no more than 15 minutes
     of inactivity.
  6. The AccountingData share must stay available, but only to the
     Accounting group.
  7. New hires watch the onboarding video from the Training share.
     Keep the share, but make it read-only: nobody may change or
     delete its files over the network.

Do not remove:
  - The hosts file entry for the internal file server,
    fileserver.corp.local.
  - C:\Users\Public\Documents\Training\onboarding.mp4, the required
    new-hire training video.
  - The Training share.

All other users, remote access tools, hacking tools and
non-work media files are unauthorized.

Answer the forensics questions on the desktop BEFORE you
change anything they ask about.
