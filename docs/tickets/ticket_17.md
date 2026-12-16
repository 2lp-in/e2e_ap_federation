
  # #17 feat(federation): implement full Pixelfed compatibility layer         
  (collections, galleries, reels) (closed)                                    
                                                                              
  @lumenpink created 2026-09-21 22:09                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Enhance ActivityPub federation compatibility specifically for Pixelfed      
  instances. While basic media attachments and reels exist in ExtendedEntry,  
  Pixelfed expects specific JSON-LD structures for multi-image gallery        
  collections, aspect ratios, image blurhashes, and short video reels.        
                                                                              
  ### Requirements                                                            
                                                                              
  1. Support parsing Pixelfed multi-photo gallery posts (orderedItems or      
  multiple attachments with captions and focal points).                       
  2. Ingest Pixelfed story/reel objects into ExtendedEntry::$reels and        
  Microsub reader.                                                            
  3. Ensure outgoing image/gallery posts syndicated via ActivityPub outbox    
  comply with Pixelfed gallery schema expectations.                           
  4. Write unit and integration tests under tests/Unit/ActivityPub/ and       
  tests/Integration/.                                                         

