my $v = $ENV{CHALK_NO_SUCH} // 1; my $r = \$v; my $s = sprintf("%s %s", $$r, $$r++); print "$s\n";
