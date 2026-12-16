
  # #25 test(interop): scaffold isolated Docker interop test harness for      
  Mastodon (closed)                                                           
                                                                              
  @lumenpink created 2026-09-21 22:10                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose test environment dedicated  
  solely to testing bidirectional federation between Indieinabox and Mastodon.
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/mastodon/docker-  
  compose.yml) running minimal Mastodon instance (web + sidekiq + postgres +  
  redis) alongside indieinabox.                                               
  2. Caddy reverse proxy mapping local domains (mastodon.local and            
  indieinabox.local).                                                         
  3. Automated provisioning script to create a test user on Mastodon, generate
  tokens, and verify follow, like, reply, poll, and CW federation.            
  4. Independent execution without starting any other federated platform.     

