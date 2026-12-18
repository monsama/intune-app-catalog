// Intune App Catalog - web interface: start-up. Loaded last (see index.html).
'use strict';

// ---------------------------------------------------------------- start
(async function start() {
  let v = 'home'; try { v = localStorage.getItem('view') || 'home'; } catch (e) { }
  showView(v);
  // The log and the state at once - the page is usable as soon as both are in.
  await Promise.all([pollServerLog(), loadState()]);
  if (state && !state.configured) showSettings('connection');
  await loadApps();
  // The list again once the settings are in (2.52.0): its next steps count the release rings - drawn before, an app
  // in pilot said Promote on the list and Next ring on its page.
  loadPrefs().then(() => { if (typeof renderApps === 'function') renderApps(); if (typeof appPageRefresh === 'function' && !$('viewApp').hidden) appPageRefresh(); });
  // Steps still running from before a reload (or another tab): shown again,
  // and finished here as if they had been started from this page.
  const running = await api('/api/jobs');
  for (const j of (running.ok && running.jobs) || []) {
    runDialog('Still running', `${j.kind} - started before this page was opened. Its output follows; the result is saved when it ends.`);
    followJob(j.job, ok => { toast(ok ? `${j.kind}: finished.` : `${j.kind}: failed - see the log.`, !ok); loadApps(); },
      { log: 'runLog', startText: `Following: ${j.kind}` });
    runHead = null;   // its title is up - a later action opens its own card (sweep 2.74.0)
    break;   // one at a time, like everything the page starts; the server finishes any others
  }
  // Settings > Automatic checks: Checks runs once when the app opens; the tab
  // shows how many findings there are, and the page stays where it was.
  if (state && state.configured && state.startup && state.startup.drift) {
    $('chkDetails').checked = !!state.startup.fullAudit;
    await runChecks();
    // Only this check at start follows "full check at start": a Run checks afterwards compares everything again (2.38.20 -
    // the box stayed off, and every later check skipped the settings and groups in Intune).
    $('chkDetails').checked = true;
    const shownN = shownFindings().length;
    // Checks is a view of Apps (2.80.38): its count on the Apps entry too, so it shows on every page.
    if (shownN) { $('tabChecks').dataset.count = shownN; $('segChecks').dataset.count = shownN; $('tabApps').dataset.checks = shownN; $('tabApps').title = `Apps - Checks found ${shownN} thing${shownN === 1 ? '' : 's'} to look at`; }
    if (shownN) activity(`${stamp()} Checks at start: ${nWord(shownN, 'finding')} - see Checks.`);
  }
})();
