
  # #32 Set up isolated Yarns and Twtxt test harness (closed)                 
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose environment to test full    
  Twtxt and Yarns compatibility (metadata headers, subject tags, markdown,    
  media embeds, and hub mentions) against real yarnd and twtd daemons.        
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/yarns/docker-     
  compose.yml) running yarnd and twtd.                                        
  2. Caddy reverse proxy mapping yarnd.local and twtd.local.                  
  3. Automated provisioning script (seed_yarnd.py) creating test users,       
  publishing sample twtxt feeds with Yarns extensions, and testing            
  timeline/mention ingestion in Indieinabox.                                  
  4. Independent execution.                                                   

