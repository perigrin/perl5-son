my $x = $ENV{CHALK_NO_SUCH} // 1; sub w { $x = 9; 5 } my $s = sprintf("%s %s", $x, scalar(w())); print "$s\n";
