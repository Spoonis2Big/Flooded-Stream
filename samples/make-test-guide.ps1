# Writes samples/test-guide.xml: a made-up XMLTV guide for the channels in test-streams.m3u,
# starting a few hours ago and running for two days, so the TV guide grid has something to show.
# Re-run it whenever the guide goes stale.

$channels = 'test.bipbop', 'test.mux', 'test.unified'
$titles = 'Morning Report', 'Nature Hour', 'City Kitchen', 'Retro Cinema', 'Science Today',
          'Late Talk', 'World Football', 'Travel Diaries', 'Night Jazz', 'Weather Watch',
          'History Files', 'Comedy Club'
$lengths = 30, 30, 60, 60, 90, 120

$start = (Get-Date).Date.AddHours((Get-Date).Hour - 3)
$end = $start.AddDays(2)
$fmt = 'yyyyMMddHHmmss zzz'
$rand = [Random]::new(42)

$sb = [Text.StringBuilder]::new()
[void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
[void]$sb.AppendLine('<tv generator-info-name="Flooded Stream sample">')
foreach ($id in $channels) {
    [void]$sb.AppendLine("  <channel id=`"$id`"><display-name>$id</display-name></channel>")
}
foreach ($id in $channels) {
    $t = $start.AddMinutes(30 * $rand.Next(0, 2))
    while ($t -lt $end) {
        $len = $lengths[$rand.Next($lengths.Count)]
        $stop = $t.AddMinutes($len)
        $title = $titles[$rand.Next($titles.Count)]
        $s = $t.ToString($fmt).Replace(':', ''); $e = $stop.ToString($fmt).Replace(':', '')
        [void]$sb.AppendLine("  <programme start=`"$s`" stop=`"$e`" channel=`"$id`">")
        [void]$sb.AppendLine("    <title>$title</title>")
        [void]$sb.AppendLine("    <desc>A sample $len-minute episode of $title.</desc>")
        [void]$sb.AppendLine('  </programme>')
        $t = $stop
    }
}
[void]$sb.AppendLine('</tv>')

$out = Join-Path $PSScriptRoot 'test-guide.xml'
[IO.File]::WriteAllText($out, $sb.ToString(), [Text.UTF8Encoding]::new($false))
Write-Host "Wrote $out"
