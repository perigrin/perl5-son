our $g = $ENV{CHALK_NO_SUCH} // 1; sub w { $g = 9; 5 } printf("%s %s\n", $g, scalar(w()));
