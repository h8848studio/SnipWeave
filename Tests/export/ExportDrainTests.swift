func testExportDrain() {
  var drain = ExportDrain()
  precondition(!drain.shouldWait())
  drain.begin()
  drain.begin()
  precondition(drain.shouldWait())
  precondition(!drain.complete())
  drain.begin()
  precondition(!drain.complete())
  precondition(drain.complete() && drain.pending == 0)
  drain.begin()
  precondition(!drain.complete())
  print("PASS export: quit waits for all writes and replies once")
}
