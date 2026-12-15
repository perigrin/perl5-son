my $i = $ENV{CHALK_NO_SUCH} // 1; my $s = $i + $i++; my $t = $i++ + $i; print "$s $t\n";
