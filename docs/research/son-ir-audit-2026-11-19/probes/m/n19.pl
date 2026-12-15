our $x = $ENV{CHALK_NO_SUCH} // 1; sub f { $x = 10; 2 } print $x + f(), "\n";
