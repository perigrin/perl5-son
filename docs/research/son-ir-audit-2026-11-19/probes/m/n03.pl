my $x = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $x, $x++); print "$s\n";
