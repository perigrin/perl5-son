our %h = (k => 1); sub g { local $h{k} = 2; $h{k} } print g(), $h{k}, "\n";
