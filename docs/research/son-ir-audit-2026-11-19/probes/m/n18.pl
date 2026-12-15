our $g = $ENV{CHALK_NO_SUCH} // 1; my @l = ($g, $g++); my $r = [$g, $g++]; print "@l @$r\n";
