
  # #27 Setup Pixelfed photo federation Docker testbed (closed)               
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose test environment dedicated  
  solely to testing photo sharing and gallery federation between Indieinabox  
  and Pixelfed.                                                               
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/pixelfed/docker-  
  compose.yml) running Pixelfed (web + worker + db + redis) alongside         
  indieinabox.                                                                
  2. Caddy reverse proxy mapping pixelfed.local and indieinabox.local.        
  3. Automated provisioning script (pixelfed_init.php) creating test accounts 
  and verifying gallery posts, multi-photo attachments, and stories/reels.    
  4. Independent execution.                                                   

